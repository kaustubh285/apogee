import Foundation

/// Notes in the launcher, with no editor and no notes window.
///
/// - Capture: `n pick up the lab results Friday` and ↵ saves a new note and closes the panel. (`note` works too.)
/// - Recall: type any words from a note, three letters or more, and it appears as a row. ↵ copies the note,
///   ⌘↵ opens it in your editor, ⌥↵ pastes it into the app you came from. Apps always rank above notes.
/// - `n` alone lists the most recent notes.
public struct NotesProvider: SearchProvider {
    private let library: NoteLibrary
    private let copy: @MainActor @Sendable (String) -> Void
    private let paste: @MainActor @Sendable (String) -> Void
    private let open: @MainActor @Sendable (URL) -> Void
    private let now: @Sendable () -> Date
    private let limit: Int

    public init(library: NoteLibrary,
                limit: Int = 3,
                now: @escaping @Sendable () -> Date = { Date() },
                copy: @escaping @MainActor @Sendable (String) -> Void,
                paste: @escaping @MainActor @Sendable (String) -> Void,
                open: @escaping @MainActor @Sendable (URL) -> Void) {
        self.library = library
        self.limit = limit
        self.now = now
        self.copy = copy
        self.paste = paste
        self.open = open
    }

    private static let triggers: Set<String> = ["n", "note"]

    public func results(for query: String) -> [SearchResult] {
        let raw = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return [] }
        let parts = raw.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        if let first = parts.first?.lowercased(), Self.triggers.contains(first) {
            guard parts.count > 1 else { return recent() }
            return capture(text: String(parts[1]))
        }
        guard raw.count >= 3 else { return [] }
        return library.search(raw, limit: limit).map(row)
    }

    // MARK: Rows

    private func capture(text: String) -> [SearchResult] {
        let library = library, now = now
        var rows = [SearchResult(
            id: "note:new:\(text)",
            title: "Save note: \(text)",
            subtitle: "New note in \(library.folder.lastPathComponent)",
            icon: .symbol("square.and.pencil"),
            primary: SearchAction("Save", confirmation: "Saved note") { library.create(text, now: now()) }
        )]
        // Notes that already say something similar, so a repeat is easy to spot.
        rows += library.search(text, limit: limit).map { row($0, section: "Similar notes") }
        return rows
    }

    private func recent() -> [SearchResult] {
        let help = SearchResult(id: "note:help", title: "Type a note after n", subtitle: "n pick up the lab results Friday",
                                icon: .symbol("square.and.pencil"), primary: SearchAction("") {})
        return [help] + library.recent(limit: 5).map { row($0, section: "Recent notes") }
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "MMM d"
        return f
    }()

    private func row(_ hit: NoteLibrary.Hit) -> SearchResult { row(hit, section: nil) }

    private func row(_ hit: NoteLibrary.Hit, section: String?) -> SearchResult {
        let library = library, copy = copy, paste = paste, open = open
        let when = Self.dateFormatter.string(from: hit.modified)
        let detail = hit.snippet.isEmpty || hit.snippet == hit.title ? when : "\(when) · \(hit.snippet)"
        let path = hit.path
        return SearchResult(
            id: "note:\(path)",
            title: hit.title,
            subtitle: detail,
            icon: .symbol("note.text"),
            primary: SearchAction("Copy", confirmation: "Copied note") { if let text = library.read(path) { copy(text) } },
            secondary: SearchAction("Open", confirmation: nil) { open(URL(fileURLWithPath: path)) },
            alternate: SearchAction("Paste") { if let text = library.read(path) { paste(text) } },
            section: section
        )
    }
}
