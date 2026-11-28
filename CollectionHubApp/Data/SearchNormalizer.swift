import Foundation
import NaturalLanguage

struct SearchNormalizer {
    static func normalize(_ text: String) -> String {
        guard !text.isEmpty else { return "" }
        let lowered = text.lowercased()
        let hans = lowered.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? lowered
        let hant = hans.applyingTransform(StringTransform("Simplified-Traditional"), reverse: false) ?? hans
        let latin = hans.applyingTransform(.toLatin, reverse: false)?
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current) ?? lowered
        return [lowered, hans, hant, latin].joined(separator: " ")
    }

    static func fuzzyMatch(_ query: String, candidate: String) -> Bool {
        let nq = normalize(query)
        let nc = normalize(candidate)
        return nc.contains(nq) || nq.split(separator: " ").allSatisfy { nc.contains($0) }
    }
}

// The same normalization is used for documents and queries. Keep this versioned
// together with the search schema when changing token generation.

enum LocalSearchTokenizer {
    static func folded(_ text: String) -> String {
        let simplified = text.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? text
        return simplified.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isHan(_ character: Character) -> Bool {
        character.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) || (0x20000...0x323AF).contains($0.value) }
    }

    private static func words(_ text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        return tokenizer.tokens(for: text.startIndex..<text.endIndex).map { String(text[$0]) }
            .filter { $0.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) } }
    }

    // Hex encoding makes each token a single safe unicode61 term, including
    // punctuation in identifiers. A prefix of encoded bytes remains a prefix.
    private static func encoded(_ token: String) -> String {
        let digits = Array("0123456789abcdef".utf8)
        var bytes: [UInt8] = [116] // "t"
        bytes.reserveCapacity(1 + token.utf8.count * 2)
        for byte in token.utf8 {
            bytes.append(digits[Int(byte >> 4)])
            bytes.append(digits[Int(byte & 15)])
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func hanRuns(_ text: String) -> [[Character]] {
        var runs: [[Character]] = []
        var run: [Character] = []
        for character in text {
            if isHan(character) { run.append(character) }
            else if !run.isEmpty { runs.append(run); run = [] }
        }
        if !run.isEmpty { runs.append(run) }
        return runs
    }

    static func document(_ text: String) -> String {
        let text = folded(text)
        let segmentedWords = words(text)
        var terms = segmentedWords
        // Character/bigram terms complement linguistic words so book titles,
        // personal names and short Chinese queries do not depend on word boundaries.
        for run in hanRuns(text) {
            let pinyin = folded(String(run).applyingTransform(.toLatin, reverse: false) ?? String(run))
            terms.append(pinyin.filter { !$0.isWhitespace })
            terms += run.map(String.init)
            if run.count > 1 {
                terms += (0..<(run.count - 1)).map { String(run[$0...($0 + 1)]) }
            }
        }
        for word in segmentedWords where word.contains(where: isHan) {
            let latin = folded(word.applyingTransform(.toLatin, reverse: false) ?? word)
            terms += words(latin)
            terms.append(latin.filter { !$0.isWhitespace })
        }
        return terms.map(encoded).joined(separator: " ")
    }

    static func matchExpression(_ query: String) -> String? {
        let text = folded(query)
        var terms: [String] = []
        for run in hanRuns(text) {
            if run.count == 1 { terms.append(encoded(String(run))) }
            else { terms += (0..<(run.count - 1)).map { encoded(String(run[$0...($0 + 1)])) } }
        }
        let nonHan = String(text.map { isHan($0) ? " " : $0 })
        terms += words(nonHan).map { encoded($0) + "*" }
        var seen: Set<String> = []
        let unique = terms.filter { seen.insert($0).inserted }
        return unique.isEmpty ? nil : unique.joined(separator: " AND ")
    }
}
