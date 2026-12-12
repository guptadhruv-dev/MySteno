import AppKit
import Foundation
import OSLog

@Observable
final class VocabularyStore {
    private static let logger = Logger(subsystem: "dev.guptadhruv.mysteno", category: "Vocabulary")
    private static let enabledKey = "vocabularyEnabled"
    private static let activeTermLimit = 150
    private static let projectTermLimit = 150
    private static let sightingHalfLife: TimeInterval = 30 * 24 * 60 * 60
    private static let sightingExpiry: TimeInterval = 120 * 24 * 60 * 60
    private static let projectRescanInterval: TimeInterval = 6 * 60 * 60
    private static let strictSimilarity: Float = 0.85
    private static let codeWords: Set<String> = [
        "todo", "fixme", "readme", "xxx", "int", "uint", "bool", "str", "dict", "func", "init", "deinit",
        "impl", "vec", "utf", "ptr", "args", "kwargs", "elif", "println", "printf", "nullable", "enum",
        "struct", "const", "async", "await", "lhs", "rhs", "idx", "tmp", "img", "btn", "src", "dst",
    ]

    private(set) var isEnabled = UserDefaults.standard.bool(forKey: enabledKey)
    private(set) var document = VocabularyDocument()
    private(set) var modelState: ModelLifecycleState = VocabularyBooster.isInstalled ? .installed : .notInstalled
    private(set) var errorMessage: String?
    private(set) var scanningProjectIDs: Set<UUID> = []

    let booster = VocabularyBooster()

    @ObservationIgnored private var ordinaryWordCache: [String: Bool] = [:]
    @ObservationIgnored private var scanTasks: [UUID: Task<Result<(ProjectScanResult, Data?), Error>, Never>] = [:]
    @ObservationIgnored private var learningGeneration = 0
    @ObservationIgnored private var modelGeneration = 0
    @ObservationIgnored private var loadTask: Task<Void, Error>?
    @ObservationIgnored private var rescanTimer: Timer?
    @ObservationIgnored private var savesSuspended = false
    private let fileURL: URL

    init() {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MySteno", isDirectory: true)
        fileURL = directory.appendingPathComponent("Vocabulary.json")
        load()
        if isEnabled {
            Task { await prepareModel() }
        }
        rescanStaleProjects()
        rescanTimer = Timer.scheduledTimer(withTimeInterval: Self.projectRescanInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.rescanStaleProjects() }
        }
    }

    var isReady: Bool {
        isEnabled && modelState == .ready
    }

    var userEntries: [VocabularyEntry] {
        document.entries.sorted { $0.text.localizedCaseInsensitiveCompare($1.text) == .orderedAscending }
    }

    var learnedProjectTerms: [String] {
        projectTermScores().map(\.text)
    }

    var blockedTerms: [String] {
        document.blockedTerms.sorted()
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
        modelGeneration += 1
        if enabled {
            Task { await prepareModel() }
        } else {
            let pending = loadTask
            loadTask = nil
            Task {
                _ = try? await pending?.value
                await booster.unload()
            }
            modelState = VocabularyBooster.isInstalled ? .installed : .notInstalled
        }
    }

    func prepareModel() async {
        guard isEnabled, modelState != .ready else { return }
        if let loadTask {
            _ = try? await loadTask.value
            return
        }
        let generation = modelGeneration
        modelState = VocabularyBooster.isInstalled ? .loading : .downloading(0)
        let booster = booster
        let progress: @Sendable (Double) -> Void = { [weak self] fraction in
            Task { @MainActor [weak self] in
                guard let self, generation == modelGeneration, case .downloading(let current) = modelState,
                      Int(fraction * 100) != Int(current * 100)
                else { return }
                modelState = .downloading(fraction)
            }
        }
        let task = Task {
            try await booster.load(progress: progress)
        }
        loadTask = task
        do {
            try await task.value
            guard generation == modelGeneration else { return }
            loadTask = nil
            modelState = .ready
            errorMessage = nil
        } catch {
            guard generation == modelGeneration else { return }
            loadTask = nil
            modelState = VocabularyBooster.isInstalled ? .failed(error.localizedDescription) : .notInstalled
            errorMessage = "The vocabulary model could not be prepared: \(error.localizedDescription)"
            Self.logger.error("Vocabulary model failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func setPack(_ pack: VocabularyPack, enabled: Bool) {
        if enabled {
            document.enabledPacks.insert(pack)
        } else {
            document.enabledPacks.remove(pack)
        }
        save()
    }

    @discardableResult
    func addTerm(_ rawText: String, aliases rawAliases: [String] = [], origin: VocabularyOrigin = .manual) -> Bool {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 60 else { return false }
        let key = text.lowercased()
        let aliases = rawAliases
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.lowercased() != key }
        document.blockedTerms.remove(key)
        if let index = document.entries.firstIndex(where: { $0.text.lowercased() == key }) {
            var entry = document.entries[index]
            entry.text = text
            for alias in aliases where !entry.aliases.contains(where: { $0.lowercased() == alias.lowercased() }) {
                entry.aliases.append(alias)
            }
            if origin == .manual { entry.origin = .manual }
            entry.addedAt = .now
            document.entries[index] = entry
        } else {
            document.entries.append(VocabularyEntry(id: UUID(), text: text, aliases: aliases, origin: origin, addedAt: .now))
        }
        save()
        return true
    }

    func removeEntry(_ entry: VocabularyEntry) {
        document.entries.removeAll { $0.id == entry.id }
        document.blockedTerms.insert(entry.text.lowercased())
        save()
    }

    func removeAlias(_ alias: String, from entry: VocabularyEntry) {
        guard let index = document.entries.firstIndex(where: { $0.id == entry.id }) else { return }
        document.entries[index].aliases.removeAll { $0 == alias }
        save()
    }

    func blockTerm(_ text: String) {
        document.blockedTerms.insert(text.lowercased())
        save()
    }

    func unblockTerm(_ text: String) {
        document.blockedTerms.remove(text)
        save()
    }

    func learn(_ corrections: [LearnedCorrection]) -> Int {
        var learned = 0
        for correction in corrections where correction.isLearnable {
            let aliases = correction.heard.lowercased() == correction.corrected.lowercased() ? [] : [correction.heard]
            if addTerm(correction.corrected, aliases: aliases, origin: .correction) { learned += 1 }
        }
        return learned
    }

    func corrections(heard: String, corrected: String) -> [LearnedCorrection] {
        CorrectionLearner.corrections(heard: heard, corrected: corrected, isOrdinaryWord: isOrdinaryWord)
    }

    func clearLearned() {
        learningGeneration += 1
        for task in scanTasks.values { task.cancel() }
        scanTasks.removeAll()
        scanningProjectIDs.removeAll()
        document.entries.removeAll { $0.origin == .correction }
        for index in document.entries.indices {
            document.entries[index].aliases = []
        }
        document.sightings.removeAll()
        for index in document.projects.indices {
            document.projects[index].terms = [:]
            document.projects[index].lastScannedAt = nil
        }
        save()
    }

    func plan() -> VocabularyPlan? {
        guard isEnabled else { return nil }
        let includesAcousticTerms = modelState == .ready
        let blocked = document.blockedTerms
        var seen = Set<String>()
        var terms: [VocabularyPlan.Term] = []
        func append(_ term: VocabularyPlan.Term) {
            let key = term.text.lowercased()
            guard includesAcousticTerms || isSafeTextReplacement(term.text) else { return }
            guard terms.count < Self.activeTermLimit, !blocked.contains(key), seen.insert(key).inserted else { return }
            var term = term
            if VocabularyText.extendsOrdinaryWord(term.text, isOrdinaryWord: isOrdinaryWord) {
                term.minimumSimilarity = Self.strictSimilarity
            }
            terms.append(term)
        }

        let now = Date.now
        let entries = document.entries.sorted {
            recency(of: $0, now: now) > recency(of: $1, now: now)
        }
        for entry in entries {
            append(VocabularyPlan.Term(text: entry.text, aliases: entry.aliases))
        }

        let packTerms = document.enabledPacks.sorted { $0.rawValue < $1.rawValue }.flatMap(\.terms)
        let projectScores = projectTermScores()
        let projectKeys = Set(projectScores.map { $0.text.lowercased() })
        let sighted = document.sightings
            .compactMap { key, sighting -> (String, Double)? in
                let weight = decayed(sighting, now: now)
                return weight >= 0.5 ? (key, weight) : nil
            }
            .sorted { $0.1 > $1.1 }
        let candidatesByKey = Dictionary(
            (packTerms + projectScores.map { VocabularyPlan.Term(text: $0.text, aliases: []) }).map { ($0.text.lowercased(), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        for (key, _) in sighted {
            if let term = candidatesByKey[key] { append(term) }
        }
        for term in packTerms where projectKeys.contains(term.text.lowercased()) {
            append(term)
        }
        for score in projectScores {
            append(VocabularyPlan.Term(text: score.text, aliases: []))
        }
        for term in packTerms {
            append(term)
        }

        var rules: [VocabularyRule] = []
        var ruleKeys = Set<[String]>()
        func addRule(_ phrase: String, replacement: String) {
            let words = VocabularyText.keys(in: phrase)
            guard !words.isEmpty, ruleKeys.insert(words).inserted else { return }
            rules.append(VocabularyRule(words: words, replacement: replacement))
        }
        for entry in document.entries where !blocked.contains(entry.text.lowercased()) {
            for alias in entry.aliases where isSafeTextReplacement(alias) {
                addRule(alias, replacement: entry.text)
            }
        }
        for term in terms {
            for alias in term.aliases where isSafeTextReplacement(alias) {
                addRule(alias, replacement: term.text)
            }
            if isSafeTextReplacement(term.text) {
                addRule(term.text, replacement: term.text)
            }
        }
        let watched = Array(Set(candidatesByKey.values.map(\.text) + document.entries.map(\.text)))
        return VocabularyPlan(terms: includesAcousticTerms ? terms : [], rules: rules, watchedTerms: watched)
    }

    func recordSightings(_ terms: Set<String>) {
        guard !terms.isEmpty else { return }
        let now = Date.now
        for term in terms {
            let key = term.lowercased()
            var sighting = document.sightings[key] ?? VocabularySighting(count: 0, lastSeenAt: now)
            sighting.count = decayed(sighting, now: now) + 1
            sighting.lastSeenAt = now
            document.sightings[key] = sighting
        }
        document.sightings = document.sightings.filter { now.timeIntervalSince($0.value.lastSeenAt) < Self.sightingExpiry }
        save()
    }

    func addProject() {
        let panel = NSOpenPanel()
        panel.title = "Learn Vocabulary from a Folder"
        panel.message = "MySteno reads code and documents in this folder to learn the names you use. Only the names are kept."
        panel.prompt = "Learn"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            let path = url.standardizedFileURL.path
            guard !document.projects.contains(where: { $0.displayPath == displayPath(for: path) }) else { continue }
            do {
                let bookmark = try url.bookmarkData(
                    options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                    includingResourceValuesForKeys: nil,
                    relativeTo: nil
                )
                let project = VocabularyProject(
                    id: UUID(),
                    bookmark: bookmark,
                    displayPath: displayPath(for: path),
                    lastScannedAt: nil,
                    terms: [:],
                    scanError: nil
                )
                document.projects.append(project)
                save()
                scan(project.id)
            } catch {
                errorMessage = "Could not keep access to “\(url.lastPathComponent)”: \(error.localizedDescription)"
                Self.logger.error("Saving project bookmark failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func removeProject(_ project: VocabularyProject) {
        scanTasks[project.id]?.cancel()
        scanTasks[project.id] = nil
        scanningProjectIDs.remove(project.id)
        document.projects.removeAll { $0.id == project.id }
        save()
    }

    func rescanAllProjects() {
        for project in document.projects { scan(project.id) }
    }

    func clearError() {
        errorMessage = nil
    }

    private func rescanStaleProjects() {
        let now = Date.now
        for project in document.projects
        where project.lastScannedAt.map({ now.timeIntervalSince($0) >= Self.projectRescanInterval }) ?? true {
            scan(project.id)
        }
    }

    func scan(_ projectID: UUID) {
        guard scanTasks[projectID] == nil,
              let project = document.projects.first(where: { $0.id == projectID })
        else { return }
        scanningProjectIDs.insert(projectID)
        let bookmark = project.bookmark
        let generation = learningGeneration
        let task = Task.detached(priority: .utility) { () -> Result<(ProjectScanResult, Data?), Error> in
                do {
                    var stale = false
                    let url = try URL(
                        resolvingBookmarkData: bookmark,
                        options: [.withSecurityScope],
                        relativeTo: nil,
                        bookmarkDataIsStale: &stale
                    )
                    let started = url.startAccessingSecurityScopedResource()
                    defer { if started { url.stopAccessingSecurityScopedResource() } }
                    let refreshed = stale
                        ? try? url.bookmarkData(
                            options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                            includingResourceValuesForKeys: nil,
                            relativeTo: nil
                        )
                        : nil
                    return .success((try ProjectVocabularyScanner.scan(root: url), refreshed))
                } catch {
                    return .failure(error)
                }
        }
        scanTasks[projectID] = task
        Task { [weak self] in
            let result = await task.value
            self?.finishScan(projectID, task: task, generation: generation, result: result)
        }
    }

    private func finishScan(
        _ projectID: UUID,
        task: Task<Result<(ProjectScanResult, Data?), Error>, Never>,
        generation: Int,
        result: Result<(ProjectScanResult, Data?), Error>
    ) {
        guard scanTasks[projectID] == task else { return }
        scanTasks[projectID] = nil
        scanningProjectIDs.remove(projectID)
        guard generation == learningGeneration, !task.isCancelled else { return }
        guard let index = document.projects.firstIndex(where: { $0.id == projectID }) else { return }
        switch result {
        case .success(let (scan, refreshedBookmark)):
            let filtered = scan.candidates
                .filter { isUsefulProjectTerm($0.key, fromManifest: scan.manifestNames.contains($0.key)) }
                .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
                .prefix(Self.projectTermLimit)
            document.projects[index].terms = Dictionary(uniqueKeysWithValues: filtered.map { ($0.key, $0.value) })
            document.projects[index].lastScannedAt = .now
            document.projects[index].scanError = nil
            if let refreshedBookmark { document.projects[index].bookmark = refreshedBookmark }
            Self.logger.notice(
                "Project scan files=\(scan.scannedFileCount, privacy: .public) candidates=\(scan.candidates.count, privacy: .public) kept=\(filtered.count, privacy: .public)"
            )
        case .failure(let error):
            if error is CancellationError { return }
            document.projects[index].scanError = error.localizedDescription
            Self.logger.error("Project scan failed: \(error.localizedDescription, privacy: .public)")
        }
        save()
    }

    private func projectTermScores() -> [(text: String, score: Int)] {
        var scores: [String: (text: String, score: Int)] = [:]
        for project in document.projects {
            for (term, count) in project.terms {
                let key = term.lowercased()
                guard !document.blockedTerms.contains(key) else { continue }
                let existing = scores[key]
                scores[key] = (existing?.text ?? term, (existing?.score ?? 0) + count)
            }
        }
        return scores.values.sorted { $0.score != $1.score ? $0.score > $1.score : $0.text < $1.text }
    }

    private func isUsefulProjectTerm(_ term: String, fromManifest: Bool) -> Bool {
        let parts = VocabularyText.identifierParts(term)
        guard !parts.isEmpty, !parts.contains(where: Self.codeWords.contains) else { return false }
        if parts.count == 1 || fromManifest {
            return !isOrdinaryWord(parts.joined())
        }
        let minimumPartLength = term.first?.isLowercase == true ? 4 : 3
        return parts.contains { $0.count >= minimumPartLength && !isOrdinaryWord($0) }
    }

    private func isSafeTextReplacement(_ phrase: String) -> Bool {
        let words = VocabularyText.words(in: phrase)
        guard !words.isEmpty else { return false }
        return words.contains { $0.key.count >= 2 && !isOrdinaryWord($0.key) }
    }

    func isOrdinaryWord(_ word: String) -> Bool {
        let key = word.lowercased()
        if let cached = ordinaryWordCache[key] { return cached }
        let range = NSSpellChecker.shared.checkSpelling(
            of: key,
            startingAt: 0,
            language: "en",
            wrap: false,
            inSpellDocumentWithTag: 0,
            wordCount: nil
        )
        let ordinary = range.location == NSNotFound
        ordinaryWordCache[key] = ordinary
        return ordinary
    }

    private func recency(of entry: VocabularyEntry, now: Date) -> Date {
        max(entry.addedAt, document.sightings[entry.text.lowercased()]?.lastSeenAt ?? .distantPast)
    }

    private func decayed(_ sighting: VocabularySighting, now: Date) -> Double {
        let elapsed = max(0, now.timeIntervalSince(sighting.lastSeenAt))
        return sighting.count * pow(0.5, elapsed / Self.sightingHalfLife)
    }

    private func displayPath(for path: String) -> String {
        path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~")
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            document = try decoder.decode(VocabularyDocument.self, from: data)
        } catch {
            Self.logger.error("Reading vocabulary failed: \(error.localizedDescription, privacy: .public)")
            let stamp = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
                .replacingOccurrences(of: ":", with: "-")
            let backup = fileURL.deletingLastPathComponent().appendingPathComponent("Vocabulary-unreadable-\(stamp).json")
            do {
                try FileManager.default.moveItem(at: fileURL, to: backup)
                errorMessage = "Your vocabulary file could not be read, so MySteno started with an empty vocabulary. The unreadable file was kept as \(backup.lastPathComponent)."
            } catch {
                savesSuspended = true
                errorMessage = "Your vocabulary file could not be read or set aside, so vocabulary changes will not be saved until MySteno restarts."
                Self.logger.error("Keeping unreadable vocabulary failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func save() {
        guard !savesSuspended else { return }
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.sortedKeys]
            try encoder.encode(document).write(to: fileURL, options: .atomic)
        } catch {
            errorMessage = "Your vocabulary could not be saved: \(error.localizedDescription)"
            Self.logger.error("Saving vocabulary failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
