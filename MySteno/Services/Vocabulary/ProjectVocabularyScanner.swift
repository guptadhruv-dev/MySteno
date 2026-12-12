import Foundation

nonisolated struct ProjectScanResult: Sendable {
    let candidates: [String: Int]
    let manifestNames: Set<String>
    let scannedFileCount: Int
}

nonisolated enum ProjectVocabularyScanner {
    private static let maximumFileCount = 20_000
    private static let maximumFileBytes = 1_024 * 1_024
    private static let maximumTotalBytes = 200 * 1_024 * 1_024
    private static let maximumCandidates = 600
    private static let manifestScore = 6
    private static let declarationScore = 4

    private static let skippedDirectories: Set<String> = [
        ".git", ".hg", ".svn", "node_modules", "bower_components", "Pods", "Carthage", "DerivedData",
        "build", "Build", "dist", "out", "target", ".build", ".swiftpm", "vendor", ".venv", "venv",
        "env", "__pycache__", ".tox", ".mypy_cache", ".pytest_cache", ".next", ".nuxt", ".svelte-kit",
        ".gradle", ".idea", ".vscode", "coverage", "tmp", "logs", "xcuserdata",
    ]

    private static let sourceExtensions: Set<String> = [
        "swift", "m", "mm", "h", "hpp", "c", "cc", "cpp", "rs", "go", "py", "rb", "js", "jsx", "mjs",
        "cjs", "ts", "tsx", "vue", "svelte", "java", "kt", "kts", "scala", "cs", "fs", "php", "ex",
        "exs", "erl", "clj", "dart", "lua", "sh", "zsh", "bash", "sql", "graphql", "proto", "tf",
        "md", "markdown", "rst", "txt", "toml", "yaml", "yml", "json", "gradle", "xcconfig",
    ]

    private static let manifestNames: Set<String> = [
        "package.json", "Package.swift", "requirements.txt", "pyproject.toml", "Cargo.toml", "go.mod",
        "Gemfile", "Podfile", "build.gradle", "build.gradle.kts", "composer.json", "mix.exs", "pubspec.yaml",
    ]

    private static let skippedFileNames: Set<String> = [
        "package-lock.json", "yarn.lock", "pnpm-lock.yaml", "Package.resolved", "Cargo.lock",
        "Podfile.lock", "Gemfile.lock", "poetry.lock", "go.sum", "composer.lock",
    ]

    private static let skippedPrefixes = ["xct", "xcui", "utf"]

    static func scan(root: URL) throws -> ProjectScanResult {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .isRegularFileKey]
        _ = try root.checkResourceIsReachable()
        let enumerationErrors = ScanErrors()
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, error in
                enumerationErrors.record(error)
                return true
            }
        ) else {
            throw CocoaError(.fileReadNoPermission, userInfo: [NSURLErrorKey: root])
        }

        let identifierPattern = #/[A-Za-z][A-Za-z0-9]*(?:[._+#-][A-Za-z0-9]+)*/#
        let declarationPattern = #/(?:^|[^A-Za-z0-9_])(?:class|struct|enum|protocol|actor|extension|interface|type|trait|impl|object|module|namespace|record|typealias|def|fn|func|function)\s+([A-Za-z][A-Za-z0-9]*)/#
        let ignored = gitignoredNames(at: root)
        var fileCounts: [String: Int] = [:]
        var declared = Set<String>()
        var manifestTerms = Set<String>()
        var scannedFiles = 0
        var totalBytes = 0

        for case let url as URL in enumerator {
            try Task.checkCancellation()
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isSymbolicLink == true {
                enumerator.skipDescendants()
                continue
            }
            let name = url.lastPathComponent
            if values?.isDirectory == true {
                if skippedDirectories.contains(name) || ignored.directories.contains(name) {
                    enumerator.skipDescendants()
                }
                continue
            }
            guard values?.isRegularFile == true,
                  !ignored.files.contains(name),
                  !ignored.extensions.contains(url.pathExtension.lowercased())
            else { continue }
            let isManifest = manifestNames.contains(name)
            guard isManifest || sourceExtensions.contains(url.pathExtension.lowercased()),
                  !skippedFileNames.contains(name),
                  let size = values?.fileSize, size > 0, size <= maximumFileBytes
            else { continue }
            guard scannedFiles < maximumFileCount, totalBytes + size <= maximumTotalBytes else { break }
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
                  let text = String(data: data, encoding: .utf8)
            else { continue }
            scannedFiles += 1
            totalBytes += size

            if isManifest {
                manifestTerms.formUnion(dependencyNames(in: text, manifest: name))
            }
            var fileTerms = Set<String>()
            for match in text.matches(of: identifierPattern) {
                let token = String(match.output)
                if isCandidate(token) { fileTerms.insert(token) }
            }
            for term in fileTerms { fileCounts[term, default: 0] += 1 }
            for match in text.matches(of: declarationPattern) {
                let token = String(match.output.1)
                if isCandidate(token) { declared.insert(token) }
            }
        }

        if scannedFiles == 0, let error = enumerationErrors.first {
            throw error
        }

        var scores: [String: Int] = [:]
        for (term, count) in fileCounts where count >= 2 || declared.contains(term) {
            let frequency = Int((log2(Double(count) + 1) * 3).rounded())
            let length = min(term.count, 16) / 4
            scores[term] = frequency + length + (declared.contains(term) ? declarationScore : 0)
        }
        for term in manifestTerms where isCandidate(term) || term.count >= 3 {
            scores[term, default: 0] += manifestScore
        }
        let kept = scores.sorted { lhs, rhs in
            lhs.value != rhs.value ? lhs.value > rhs.value : lhs.key < rhs.key
        }
        .prefix(maximumCandidates)
        return ProjectScanResult(
            candidates: Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) }),
            manifestNames: manifestTerms,
            scannedFileCount: scannedFiles
        )
    }

    private static func gitignoredNames(at root: URL) -> (directories: Set<String>, files: Set<String>, extensions: Set<String>) {
        guard let text = try? String(contentsOf: root.appendingPathComponent(".gitignore"), encoding: .utf8) else {
            return ([], [], [])
        }
        var directories = Set<String>()
        var files = Set<String>()
        var extensions = Set<String>()
        for line in text.split(whereSeparator: \.isNewline) {
            var pattern = line.trimmingCharacters(in: .whitespaces)
            guard !pattern.isEmpty, !pattern.hasPrefix("#"), !pattern.hasPrefix("!") else { continue }
            if pattern.hasPrefix("*."), !pattern.dropFirst(2).contains(where: { "*?[/".contains($0) }) {
                extensions.insert(pattern.dropFirst(2).lowercased())
                continue
            }
            let isDirectory = pattern.hasSuffix("/")
            pattern = pattern.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !pattern.isEmpty, !pattern.contains(where: { "*?[/".contains($0) }) else { continue }
            if isDirectory {
                directories.insert(pattern)
            } else {
                directories.insert(pattern)
                files.insert(pattern)
            }
        }
        return (directories, files, extensions)
    }

    static func isCandidate(_ token: String) -> Bool {
        guard (3...32).contains(token.count),
              token.contains(where: \.isLetter),
              !isOpaque(token)
        else { return false }
        if token.contains("_") || skippedPrefixes.contains(where: token.lowercased().hasPrefix) { return false }
        if token.contains("."), !token.lowercased().hasSuffix(".js") { return false }
        if token.contains("-"), token.contains(where: \.isNumber) { return false }
        return VocabularyText.hasInternalStructure(token) || token.first?.isUppercase == true
    }

    private static func isOpaque(_ token: String) -> Bool {
        let digits = token.filter(\.isNumber).count
        if digits * 3 > token.count { return true }
        if token.count >= 12, token.allSatisfy(\.isHexDigit) { return true }
        let letters = token.filter(\.isLetter)
        if letters.count >= 10, letters.allSatisfy(\.isUppercase) { return true }
        return false
    }

    private static func dependencyNames(in text: String, manifest: String) -> Set<String> {
        var names = Set<String>()
        switch manifest {
        case "package.json", "composer.json":
            guard let data = text.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return [] }
            for key in ["dependencies", "devDependencies", "peerDependencies", "require", "require-dev"] {
                guard let dependencies = object[key] as? [String: Any] else { continue }
                for name in dependencies.keys {
                    names.insert(String(name.split(separator: "/").last ?? Substring(name)))
                }
            }
            if let name = object["name"] as? String {
                names.insert(String(name.split(separator: "/").last ?? Substring(name)))
            }
        case "Package.swift":
            for match in text.matches(of: #/\.package\([^)]*url:\s*"[^"]*\/([^"\/]+?)(?:\.git)?"/#) {
                names.insert(String(match.output.1))
            }
            for match in text.matches(of: #/\.product\(\s*name:\s*"([^"]+)"/#) {
                names.insert(String(match.output.1))
            }
            for match in text.matches(of: #/name:\s*"([^"]+)"/#) {
                names.insert(String(match.output.1))
            }
        case "go.mod":
            for match in text.matches(of: #/(?m)^\s*(?:require\s+)?([\w.\-]+\/[\w.\-\/]+)\s+v[0-9]/#) {
                if let last = match.output.1.split(separator: "/").last { names.insert(String(last)) }
            }
        default:
            for line in text.split(whereSeparator: \.isNewline) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty, !trimmed.hasPrefix("#"), !trimmed.hasPrefix("//") else { continue }
                if let match = trimmed.firstMatch(of: #/^(?:gem|pod|implementation|api)\s*\(?\s*['"]([^'":\/]+)/#) {
                    names.insert(String(match.output.1))
                } else if let match = trimmed.firstMatch(of: #/^"?([A-Za-z][A-Za-z0-9_.\-]*)"?\s*(?:[=<>~!]=?|\[|;|$)/#),
                          manifest == "requirements.txt" || manifest == "Cargo.toml" || manifest == "pyproject.toml" {
                    names.insert(String(match.output.1))
                }
            }
        }
        return names.filter { $0.count >= 3 && $0.count <= 32 }
    }
}

private nonisolated final class ScanErrors: @unchecked Sendable {
    private let lock = NSLock()
    private var errors: [Error] = []

    func record(_ error: Error) {
        lock.withLock { errors.append(error) }
    }

    var first: Error? {
        lock.withLock { errors.first }
    }
}
