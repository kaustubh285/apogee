import Foundation

/// Text snippets: a trigger mapped to text, kept as plain JSON the user can edit by hand
/// (`~/Library/Application Support/Apogee/snippets.json`). Re-read each time the launcher
/// opens; a half-edited, invalid file keeps the last good snippets.
public final class SnippetStore: @unchecked Sendable {
    public static let starter: [String: String] = [
        ";date": "{date}",
        ";now": "{date} {time}",
    ]

    private let starterContents: [String: String]
    private let lock = NSLock()
    private var snippets: [String: String] = [:]   // keyed by lowercased trigger
    public let fileURL: URL?

    /// Pass nil for an in-memory store (tests). A missing file is created with a couple of
    /// examples so there is something to find and edit.
    public init(fileURL: URL?, initial: [String: String] = [:], starter: [String: String] = SnippetStore.starter) {
        self.fileURL = fileURL
        self.starterContents = starter
        snippets = Dictionary(uniqueKeysWithValues: initial.map { ($0.key.lowercased(), $0.value) })
        reload()
    }

    /// Triggers (lowercased) to their raw text, with placeholders unexpanded.
    public var all: [String: String] {
        lock.lock(); defer { lock.unlock() }
        return snippets
    }

    /// Adds or replaces a snippet and saves the file. Reads the file first, so a hand edit
    /// made since the last reload is not lost.
    public func set(_ trigger: String, to text: String) {
        reload()
        let key = trigger.trimmingCharacters(in: .whitespaces).lowercased()
        guard !key.isEmpty else { return }
        lock.lock(); snippets[key] = text; lock.unlock()
        save()
    }

    public func remove(_ trigger: String) {
        reload()
        lock.lock(); snippets[trigger.trimmingCharacters(in: .whitespaces).lowercased()] = nil; lock.unlock()
        save()
    }

    private func save() {
        guard let fileURL else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? encoder.encode(all).write(to: fileURL, options: .atomic)
    }

    public func reload() {
        guard let fileURL else { return }
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? encoder.encode(starterContents).write(to: fileURL, options: .atomic)
        }
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String: String].self, from: data) else { return }
        var folded: [String: String] = [:]
        for (trigger, text) in decoded {
            let key = trigger.trimmingCharacters(in: .whitespaces).lowercased()
            if !key.isEmpty { folded[key] = text }
        }
        lock.lock(); snippets = folded; lock.unlock()
    }
}

public enum SnippetExpander {
    /// `{date}` is "Dec 21, 2026", `{time}` is "7:52 PM", in the current time zone.
    public static func expand(_ text: String, now: Date = Date(), timeZone: TimeZone = .current) -> String {
        guard text.contains("{") else { return text }
        func format(_ pattern: String) -> String {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US")
            f.timeZone = timeZone
            f.dateFormat = pattern
            return f.string(from: now)
        }
        return text
            .replacingOccurrences(of: "{date}", with: format("MMM d, yyyy"))
            .replacingOccurrences(of: "{time}", with: format("h:mm a"))
    }
}
