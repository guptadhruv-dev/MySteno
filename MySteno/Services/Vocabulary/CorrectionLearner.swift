import Foundation

nonisolated struct LearnedCorrection: Hashable, Identifiable, Sendable {
    let heard: String
    let corrected: String
    let isLearnable: Bool

    var id: String { "\(heard)\u{1F}\(corrected)" }
}

nonisolated enum CorrectionLearner {
    private static let maximumCorrectedWords = 4
    private static let maximumHeardWords = 6
    private static let maximumChangedFraction = 0.5
    private static let maximumAlignmentCells = 4_000_000

    static func corrections(
        heard: String,
        corrected: String,
        isOrdinaryWord: (String) -> Bool
    ) -> [LearnedCorrection] {
        let heardWords = VocabularyText.words(in: heard)
        let correctedWords = VocabularyText.words(in: corrected)
        guard !heardWords.isEmpty, !correctedWords.isEmpty,
              heardWords.count * correctedWords.count <= maximumAlignmentCells
        else { return [] }

        let hunks = changedHunks(heardWords.map(\.key), correctedWords.map(\.key), heardWords, correctedWords)
        let changedWordCount = hunks.reduce(0) { $0 + max($1.heard.count, $1.corrected.count) }
        guard Double(changedWordCount) <= Double(max(heardWords.count, correctedWords.count)) * maximumChangedFraction else {
            return []
        }

        let pairs = hunks.flatMap { hunk -> [Hunk] in
            guard hunk.heard.count > 1, hunk.heard.count == hunk.corrected.count else { return [hunk] }
            return hunk.heard.indices.map { index in
                Hunk(
                    heard: [hunk.heard[index]],
                    corrected: [hunk.corrected[index]],
                    startsSentence: index == 0 && hunk.startsSentence
                )
            }
        }
        var seen = Set<String>()
        return pairs.compactMap { hunk -> LearnedCorrection? in
            guard !hunk.heard.isEmpty, !hunk.corrected.isEmpty else { return nil }
            let heardText = hunk.heard.map { String($0.core) }.joined(separator: " ")
            let correctedText = hunk.corrected.map { String($0.core) }.joined(separator: " ")
            guard heardText != correctedText else { return nil }
            let introducesName = !hunk.startsSentence
                && hunk.corrected.contains { $0.core.first?.isUppercase == true }
                && heardText.lowercased() != correctedText.lowercased()
            let correction = LearnedCorrection(
                heard: heardText,
                corrected: correctedText,
                isLearnable: hunk.corrected.count <= maximumCorrectedWords
                    && hunk.heard.count <= maximumHeardWords
                    && (introducesName || VocabularyText.isVocabularyLike(correctedText, isOrdinaryWord: isOrdinaryWord))
            )
            return seen.insert(correction.id).inserted ? correction : nil
        }
    }

    private struct Hunk {
        var heard: [VocabularyWord] = []
        var corrected: [VocabularyWord] = []
        var startsSentence = false
    }

    private static func changedHunks(
        _ heardKeys: [String],
        _ correctedKeys: [String],
        _ heardWords: [VocabularyWord],
        _ correctedWords: [VocabularyWord]
    ) -> [Hunk] {
        let rows = heardKeys.count + 1
        let columns = correctedKeys.count + 1
        var cost = [Int](repeating: 0, count: rows * columns)
        for row in 0..<rows { cost[row * columns] = row }
        for column in 0..<columns { cost[column] = column }
        for row in 1..<rows {
            for column in 1..<columns {
                let same = heardKeys[row - 1] == correctedKeys[column - 1]
                cost[row * columns + column] = min(
                    cost[(row - 1) * columns + column] + 1,
                    cost[row * columns + column - 1] + 1,
                    cost[(row - 1) * columns + column - 1] + (same ? 0 : 1)
                )
            }
        }

        var hunks: [Hunk] = []
        var current = Hunk()
        var row = rows - 1
        var column = columns - 1
        func flush() {
            if !current.heard.isEmpty || !current.corrected.isEmpty {
                current.heard.reverse()
                current.corrected.reverse()
                current.startsSentence = startsSentence(column, correctedWords)
                hunks.append(current)
                current = Hunk()
            }
        }
        while row > 0 || column > 0 {
            let here = cost[row * columns + column]
            if row > 0, column > 0 {
                let same = heardKeys[row - 1] == correctedKeys[column - 1]
                if same, here == cost[(row - 1) * columns + column - 1] {
                    flush()
                    if heardWords[row - 1].core != correctedWords[column - 1].core {
                        hunks.append(Hunk(
                            heard: [heardWords[row - 1]],
                            corrected: [correctedWords[column - 1]],
                            startsSentence: startsSentence(column - 1, correctedWords)
                        ))
                    }
                    row -= 1
                    column -= 1
                    continue
                }
                if here == cost[(row - 1) * columns + column - 1] + 1 {
                    current.heard.append(heardWords[row - 1])
                    current.corrected.append(correctedWords[column - 1])
                    row -= 1
                    column -= 1
                    continue
                }
            }
            if row > 0, here == cost[(row - 1) * columns + column] + 1 {
                current.heard.append(heardWords[row - 1])
                row -= 1
            } else {
                current.corrected.append(correctedWords[column - 1])
                column -= 1
            }
        }
        flush()
        return hunks.reversed()
    }

    private static func startsSentence(_ index: Int, _ words: [VocabularyWord]) -> Bool {
        index == 0 || words[index - 1].trailing.contains { ".!?:".contains($0) }
    }
}
