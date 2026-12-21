import Foundation

/// Match quality, best first. Prefix beats word starts beats a scattered subsequence.
public enum MatchTier: Int, Comparable, Sendable {
    case subsequence = 1, wordStart = 2, prefix = 3

    public static func < (a: MatchTier, b: MatchTier) -> Bool { a.rawValue < b.rawValue }
}

public enum FuzzyMatch {
    /// Case and diacritic insensitive, spaces in the query ignored for subsequence matching.
    public static func tier(query: String, in name: String) -> MatchTier? {
        let q = fold(query)
        let n = fold(name)
        guard !q.isEmpty, !n.isEmpty else { return nil }

        if n.hasPrefix(q) { return .prefix }

        // Word starts: the query begins a later word ("code" in "Visual Studio Code"),
        // starts a run of words ("studio c"), or spells initials ("vsc").
        let words = n.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        for i in words.indices {
            let rest = words[i...].joined(separator: " ")
            if rest.hasPrefix(q) { return .wordStart }
        }
        let compact = q.filter { !$0.isWhitespace }
        let initials = String(words.compactMap(\.first))
        if compact.count >= 2, initials.hasPrefix(compact) { return .wordStart }

        if isSubsequence(compact, of: n.filter { !$0.isWhitespace }) { return .subsequence }
        return nil
    }

    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespaces)
    }

    private static func isSubsequence(_ needle: String, of haystack: String) -> Bool {
        var it = haystack.makeIterator()
        for c in needle {
            var found = false
            while let h = it.next() { if h == c { found = true; break } }
            if !found { return false }
        }
        return true
    }
}
