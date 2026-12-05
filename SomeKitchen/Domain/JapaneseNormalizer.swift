import Foundation

/// Japanese search text normalization supporting full-width/half-width folding,
/// NFKC compatibility normalization, katakana-to-hiragana folding, case folding,
/// and whitespace-separated multi-token AND matching.
public enum JapaneseNormalizer: Sendable {
    public static func normalizeForSearch(_ text: String) -> String {
        let compatibility = text.precomposedStringWithCompatibilityMapping
        let halfwidth = compatibility.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? compatibility
        let hiragana = halfwidth.applyingTransform(.hiraganaToKatakana, reverse: true) ?? halfwidth
        let lowered = hiragana.lowercased()

        return lowered
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// Returns `true` if every whitespace-separated token in `query` appears in at least one candidate.
    /// An empty or whitespace-only query matches all candidates.
    public static func matches(query: String, candidates: [String]) -> Bool {
        let normalizedQuery = normalizeForSearch(query)
        guard !normalizedQuery.isEmpty else {
            return true
        }

        let tokens = normalizedQuery.split(separator: " ")
        let normalizedCandidates = candidates.map(normalizeForSearch)

        return tokens.allSatisfy { token in
            normalizedCandidates.contains { candidate in
                candidate.contains(token)
            }
        }
    }
}
