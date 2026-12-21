import Foundation

/// `note` shows the scratch note and opens it; `note <text>` appends a line to it.
public struct NoteCommandsProvider: SearchProvider {
    private let text: @Sendable () -> String
    private let append: @MainActor @Sendable (String) -> Void
    private let open: @MainActor @Sendable () -> Void

    // "notes" is left to the Notes app.
    static let words: Set<String> = ["note"]

    public init(text: @escaping @Sendable () -> String,
                append: @escaping @MainActor @Sendable (String) -> Void,
                open: @escaping @MainActor @Sendable () -> Void) {
        self.text = text; self.append = append; self.open = open
    }

    public func results(for query: String) -> [SearchResult] {
        guard let q = CommandQuery(query), q.matches(Self.words) else { return [] }
        let append = append, open = open

        if !q.rawRest.isEmpty {
            let line = q.rawRest
            return [SearchResult(
                id: "note:add",
                title: "Add to note",
                subtitle: line,
                icon: .symbol("note.text.badge.plus"),
                primary: SearchAction("Add", confirmation: "Added to note") { append(line) },
                secondary: SearchAction("Open") { open() }
            )]
        }

        let lines = text().split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        let last = lines.last ?? "Empty. Type note <text> to add a line"
        return [SearchResult(
            id: "note:open",
            title: "Open note",
            subtitle: lines.isEmpty ? last : "\(lines.count) line\(lines.count == 1 ? "" : "s") · last: \(last)",
            icon: .symbol("note.text"),
            primary: SearchAction("Open") { open() }
        )]
    }
}
