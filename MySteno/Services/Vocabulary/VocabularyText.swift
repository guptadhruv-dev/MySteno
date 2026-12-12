import Foundation

nonisolated struct VocabularyWord: Sendable {
    let leading: Substring
    let core: Substring
    let trailing: Substring

    var key: String {
        core.lowercased()
    }
}

nonisolated enum VocabularyText {
    private static let edgePunctuation = CharacterSet.punctuationCharacters
        .union(.symbols)
        .subtracting(CharacterSet(charactersIn: "#+@$"))

    static func words(in text: String) -> [VocabularyWord] {
        text.split(whereSeparator: \.isWhitespace).compactMap { token -> VocabularyWord? in
            guard let start = token.firstIndex(where: { !isEdge($0) }),
                  let last = token.lastIndex(where: { !isEdge($0) })
            else { return nil }
            return VocabularyWord(
                leading: token[..<start],
                core: token[start...last],
                trailing: token[token.index(after: last)...]
            )
        }
    }

    private static func isEdge(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy { edgePunctuation.contains($0) }
    }

    static func keys(in text: String) -> [String] {
        words(in: text).map(\.key)
    }

    static func hasInternalStructure(_ word: some StringProtocol) -> Bool {
        var previousIsLowercase = false
        var letterCount = 0
        for character in word {
            if character.isNumber || character == "." || character == "_" || character == "+" || character == "#" {
                if letterCount > 0 { return true }
            }
            if character.isUppercase, previousIsLowercase { return true }
            if character.isLetter { letterCount += 1 }
            previousIsLowercase = character.isLowercase
        }
        let letters = word.filter(\.isLetter)
        return letters.count >= 2 && letters.allSatisfy(\.isUppercase)
    }

    static func identifierParts(_ identifier: some StringProtocol) -> [String] {
        var parts: [String] = []
        var current = ""
        let characters = Array(identifier)
        for (index, character) in characters.enumerated() {
            guard character.isLetter || character.isNumber else {
                if !current.isEmpty { parts.append(current) }
                current = ""
                continue
            }
            let previous = index > 0 ? characters[index - 1] : nil
            let next = index + 1 < characters.count ? characters[index + 1] : nil
            let startsWord = character.isUppercase && previous.map {
                $0.isLowercase || $0.isNumber || ($0.isUppercase && next?.isLowercase == true)
            } == true
            if startsWord, !current.isEmpty {
                parts.append(current)
                current = ""
            }
            current.append(character)
        }
        if !current.isEmpty { parts.append(current) }
        return parts.map { $0.lowercased() }
    }

    static func extendsOrdinaryWord(
        _ term: String,
        isOrdinaryWord: (String) -> Bool
    ) -> Bool {
        let letters = String(term.lowercased().filter { $0.isLetter || $0.isNumber })
        guard letters.count >= 5 else { return false }
        for length in stride(from: letters.count - 1, through: 4, by: -1)
        where length * 10 >= letters.count * 7 {
            if isOrdinaryWord(String(letters.prefix(length))) || isOrdinaryWord(String(letters.suffix(length))) {
                return true
            }
        }
        return false
    }

    static func isVocabularyLike(
        _ text: String,
        isOrdinaryWord: (String) -> Bool
    ) -> Bool {
        words(in: text).contains { word in
            hasInternalStructure(word.core) || !isOrdinaryWord(word.key)
        }
    }

    static func contains(_ text: String, phrase: [String]) -> Bool {
        guard !phrase.isEmpty else { return false }
        let keys = keys(in: text)
        guard keys.count >= phrase.count else { return false }
        for start in 0...(keys.count - phrase.count)
        where keys[start..<(start + phrase.count)].elementsEqual(phrase) {
            return true
        }
        return false
    }

    static func applying(
        _ rules: [VocabularyRule],
        to text: String
    ) -> (text: String, applied: [String]) {
        guard !rules.isEmpty else { return (text, []) }
        let rulesByFirstWord = Dictionary(grouping: rules) { $0.words[0] }
            .mapValues { $0.sorted { $0.words.count > $1.words.count } }
        let words = words(in: text)
        var output = ""
        var copiedUpTo = text.startIndex
        var applied: [String] = []
        var index = 0
        while index < words.count {
            let match = (rulesByFirstWord[words[index].key] ?? []).first { rule in
                let end = index + rule.words.count
                guard end <= words.count else { return false }
                for offset in 1..<rule.words.count {
                    let previous = words[index + offset - 1]
                    let word = words[index + offset]
                    guard word.key == rule.words[offset],
                          text[previous.core.endIndex..<word.core.startIndex] == " "
                    else { return false }
                }
                return true
            }
            guard let match else {
                index += 1
                continue
            }
            let first = words[index]
            let last = words[index + match.words.count - 1]
            let replacement = core(of: match.replacement)
            let original = text[first.core.startIndex..<last.core.endIndex]
            if original != replacement {
                output += text[copiedUpTo..<first.core.startIndex]
                output += replacement
                copiedUpTo = last.core.endIndex
                applied.append(match.replacement)
            }
            index += match.words.count
        }
        guard !applied.isEmpty else { return (text, []) }
        output += text[copiedUpTo...]
        return (output, applied)
    }

    private static func core(of phrase: String) -> Substring {
        let words = words(in: phrase)
        guard let first = words.first, let last = words.last else { return Substring(phrase) }
        return phrase[first.core.startIndex..<last.core.endIndex]
    }
}
