import Foundation

struct SearchNormalizer {
    static func normalize(_ text: String) -> String {
        guard !text.isEmpty else { return "" }
        let lowered = text.lowercased()
        let hans = lowered.applyingTransform(StringTransform("Any-Hans"), reverse: false) ?? lowered
        let hant = lowered.applyingTransform(StringTransform("Any-Hant"), reverse: false) ?? lowered
        let latin = lowered.applyingTransform(.toLatin, reverse: false)?
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current) ?? lowered
        return [lowered, hans, hant, latin].joined(separator: " ")
    }

    static func fuzzyMatch(_ query: String, candidate: String) -> Bool {
        let nq = normalize(query)
        let nc = normalize(candidate)
        return nc.contains(nq) || nq.split(separator: " ").allSatisfy { nc.contains($0) }
    }
}
