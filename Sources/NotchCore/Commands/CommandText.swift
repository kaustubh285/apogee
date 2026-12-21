import Foundation

/// Splits "vol 40" into the command word and the rest, lowercased for matching.
struct CommandQuery {
    let word: String
    let rest: String
    /// The rest with its original case and spacing, for text that is saved (notes).
    let rawRest: String

    init?(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        word = parts[0].lowercased()
        rawRest = parts.count > 1 ? String(parts[1]) : ""
        rest = rawRest.lowercased()
    }

    func matches(_ words: Set<String>) -> Bool { words.contains(word) }
}

enum CommandFormat {
    static func percent(_ fraction: Double) -> String { "\(Int((fraction * 100).rounded()))%" }

    static func bytes(_ value: UInt64) -> String {
        let gb = Double(value) / 1_073_741_824
        if gb >= 1 { return String(format: "%.1f GB", gb) }
        return String(format: "%.0f MB", Double(value) / 1_048_576)
    }

    static func rate(_ bytesPerSecond: Double) -> String {
        switch bytesPerSecond {
        case ..<1_000: return "0 KB/s"
        case ..<1_000_000: return String(format: "%.0f KB/s", bytesPerSecond / 1_000)
        default: return String(format: "%.1f MB/s", bytesPerSecond / 1_000_000)
        }
    }
}
