import FluidAudio
import Foundation
import OSLog

actor VocabularyBooster {
    private static let logger = Logger(subsystem: "dev.guptadhruv.mysteno", category: "Vocabulary")
    private let thresholds: VocabularyBoostingSession.Thresholds

    private var models: CtcModels?
    private var session: VocabularyBoostingSession?
    private var sessionTerms: [VocabularyPlan.Term] = []

    init(cbw: Float = 0.1) {
        thresholds = VocabularyBoostingSession.Thresholds(cbw: cbw, minSimilarity: 0.7)
    }

    nonisolated static var modelDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FluidAudio", isDirectory: true)
            .appendingPathComponent("Models", isDirectory: true)
            .appendingPathComponent(Repo.parakeetCtc110m.folderName, isDirectory: true)
    }

    nonisolated static var isInstalled: Bool {
        CtcModels.modelsExist(at: modelDirectory)
    }

    var isLoaded: Bool {
        models != nil
    }

    func load(progress: @escaping @Sendable (Double) -> Void) async throws {
        guard models == nil else { return }
        models = try await CtcModels.downloadAndLoad(to: Self.modelDirectory, variant: .ctc110m) { update in
            progress(update.fractionCompleted)
        }
    }

    func unload() {
        models = nil
        session = nil
        sessionTerms = []
    }

    func apply(
        _ plan: VocabularyPlan,
        to text: String,
        tokenTimings: [TokenTiming],
        audio: [Float]
    ) async throws -> VocabularyOutcome {
        let sighted = Set(plan.watchedTerms.filter {
            VocabularyText.contains(text, phrase: VocabularyText.keys(in: $0))
        })

        var boosted = text
        var applied: [String] = []
        if !plan.terms.isEmpty, !tokenTimings.isEmpty {
            let session = try await session(for: plan.terms)
            let windows = Self.windows(tokenTimings, audioCount: audio.count)
            var windowTexts: [String] = []
            for window in windows {
                try Task.checkCancellation()
                let windowText = windows.count == 1 ? text : window.text
                guard session.hasCTCRescoringCandidates(text: windowText, tokenTimings: window.timings),
                      let output = await session.rescore(
                        text: windowText,
                        tokenTimings: window.timings,
                        audioSamples: Array(audio[window.samples])
                      ),
                      output.wasModified
                else {
                    windowTexts.append(windowText)
                    continue
                }
                let replaced = output.replacements.filter(\.shouldReplace).compactMap(\.replacementWord)
                windowTexts.append(Self.restoringCanonicalCasing(of: replaced, in: output.text, terms: plan.terms))
                applied += replaced
            }
            if !applied.isEmpty {
                boosted = windowTexts.joined(separator: " ")
                Self.logger.info("Vocabulary replaced \(applied.count, privacy: .public) span(s)")
            }
        }
        let ruled = VocabularyText.applying(plan.rules, to: boosted)
        return VocabularyOutcome(text: ruled.text, sightedTerms: sighted, appliedTerms: applied + ruled.applied)
    }

    private static func restoringCanonicalCasing(
        of replaced: [String],
        in text: String,
        terms: [VocabularyPlan.Term]
    ) -> String {
        let replacedKeys = Set(replaced.map { $0.lowercased() })
        let rules = terms
            .filter { replacedKeys.contains($0.text.lowercased()) }
            .map { VocabularyRule(words: VocabularyText.keys(in: $0.text), replacement: $0.text) }
            .filter { !$0.words.isEmpty }
        return VocabularyText.applying(rules, to: text).text
    }

    private struct Window {
        let samples: Range<Int>
        let timings: [TokenTiming]
        let text: String
    }

    private static let windowSeconds: TimeInterval = 30
    private static let singleWindowSeconds: TimeInterval = 60
    private static let windowMarginSeconds: TimeInterval = 0.5

    private static func windows(_ timings: [TokenTiming], audioCount: Int) -> [Window] {
        let sampleRate = AudioFormatConfiguration.sampleRate
        let duration = Double(audioCount) / sampleRate
        guard duration > singleWindowSeconds else {
            return [Window(samples: 0..<audioCount, timings: timings, text: "")]
        }
        var groups: [[TokenTiming]] = []
        var current: [TokenTiming] = []
        for timing in timings {
            let startsWord = timing.token.hasPrefix("\u{2581}") || timing.token.hasPrefix(" ")
            if let first = current.first, startsWord, timing.startTime - first.startTime >= windowSeconds {
                groups.append(current)
                current = []
            }
            current.append(timing)
        }
        if !current.isEmpty { groups.append(current) }
        return groups.compactMap { group -> Window? in
            guard let first = group.first, let last = group.last else { return nil }
            let startTime = max(0, first.startTime - windowMarginSeconds)
            let endTime = min(duration, last.endTime + windowMarginSeconds)
            let start = min(audioCount, Int(startTime * sampleRate))
            let end = max(start, min(audioCount, Int((endTime * sampleRate).rounded(.up))))
            let offset = Double(start) / sampleRate
            let shifted = group.map {
                TokenTiming(
                    token: $0.token,
                    tokenId: $0.tokenId,
                    startTime: $0.startTime - offset,
                    endTime: $0.endTime - offset,
                    confidence: $0.confidence
                )
            }
            let text = group.map(\.token).joined()
                .replacingOccurrences(of: "\u{2581}", with: " ")
                .trimmingCharacters(in: .whitespaces)
            return Window(samples: start..<end, timings: shifted, text: text)
        }
    }

    private func session(for terms: [VocabularyPlan.Term]) async throws -> VocabularyBoostingSession {
        if let session, sessionTerms == terms { return session }
        guard let models else { throw VocabularyBoosterError.notLoaded }
        let vocabulary = CustomVocabularyContext(terms: terms.map {
            CustomVocabularyTerm(
                text: $0.text,
                aliases: $0.aliases.isEmpty ? nil : $0.aliases,
                minSimilarity: $0.minimumSimilarity
            )
        })
        let created = try await VocabularyBoostingSession(
            vocabulary: vocabulary,
            ctcModels: models,
            config: VocabularyBoostingSession.itnDefaultConfig,
            thresholds: thresholds
        )
        session = created
        sessionTerms = terms
        return created
    }
}

private enum VocabularyBoosterError: LocalizedError {
    case notLoaded

    var errorDescription: String? {
        "The vocabulary model is not loaded."
    }
}
