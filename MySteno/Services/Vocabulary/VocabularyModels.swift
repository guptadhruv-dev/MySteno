import Foundation

nonisolated enum VocabularyOrigin: String, Codable, Sendable {
    case manual
    case correction
    case project
    case pack

    var label: String {
        switch self {
        case .manual: "Added"
        case .correction: "Correction"
        case .project: "Project"
        case .pack: "Built-in"
        }
    }
}

nonisolated struct VocabularyEntry: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    var text: String
    var aliases: [String]
    var origin: VocabularyOrigin
    var addedAt: Date
}

nonisolated struct VocabularyProject: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    var bookmark: Data
    var displayPath: String
    var lastScannedAt: Date?
    var terms: [String: Int]
    var scanError: String?
}

nonisolated struct VocabularySighting: Codable, Hashable, Sendable {
    var count: Double
    var lastSeenAt: Date
}

nonisolated struct VocabularyDocument: Codable, Sendable {
    static let currentVersion = 1

    var version = currentVersion
    var entries: [VocabularyEntry] = []
    var projects: [VocabularyProject] = []
    var enabledPacks: Set<VocabularyPack> = [.developer]
    var blockedTerms: Set<String> = []
    var sightings: [String: VocabularySighting] = [:]
}

nonisolated struct VocabularyRule: Hashable, Sendable {
    let words: [String]
    let replacement: String
}

nonisolated struct VocabularyPlan: Sendable {
    struct Term: Hashable, Sendable {
        let text: String
        let aliases: [String]
        var minimumSimilarity: Float? = nil
    }

    let terms: [Term]
    let rules: [VocabularyRule]
    let watchedTerms: [String]

    var isEmpty: Bool {
        terms.isEmpty && rules.isEmpty
    }

    var withoutRules: VocabularyPlan {
        VocabularyPlan(terms: terms, rules: [], watchedTerms: watchedTerms)
    }
}

nonisolated struct VocabularyOutcome: Sendable {
    let text: String
    let sightedTerms: Set<String>
    let appliedTerms: [String]
}
