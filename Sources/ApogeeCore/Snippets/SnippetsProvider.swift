import Foundation

/// An exact trigger shows its snippet: ↵ copies it, ⌥↵ pastes it into the app you came from.
/// `snip` lists them all (filtered by what follows). `snip add <trigger> <text>` (or just the
/// trigger, to use what is on the clipboard when you press ↵) and `snip remove` manage them
/// without touching the file, and `snip edit` opens the JSON file.
/// Exact only, never prefix, so a snippet never takes over the app list while you type.
public struct SnippetsProvider: SearchProvider {
    private let snippets: @Sendable () -> [String: String]
    private let now: @Sendable () -> Date
    private let copy: @MainActor @Sendable (String) -> Void
    private let paste: @MainActor @Sendable (String) -> Void
    private let editFile: @MainActor @Sendable () -> Void
    private let add: @MainActor @Sendable (String, String) -> Void
    private let remove: @MainActor @Sendable (String) -> Void
    /// Read only when you press ↵ on "add from the clipboard", never in the background.
    private let clipboard: @MainActor @Sendable () -> String?
    private let listLimit: Int

    public init(snippets: @escaping @Sendable () -> [String: String],
                now: @escaping @Sendable () -> Date = { Date() },
                listLimit: Int = 7,
                copy: @escaping @MainActor @Sendable (String) -> Void,
                paste: @escaping @MainActor @Sendable (String) -> Void,
                editFile: @escaping @MainActor @Sendable () -> Void,
                add: @escaping @MainActor @Sendable (String, String) -> Void = { _, _ in },
                remove: @escaping @MainActor @Sendable (String) -> Void = { _ in },
                clipboard: @escaping @MainActor @Sendable () -> String? = { nil }) {
        self.snippets = snippets
        self.now = now
        self.listLimit = listLimit
        self.copy = copy
        self.paste = paste
        self.editFile = editFile
        self.add = add
        self.remove = remove
        self.clipboard = clipboard
    }

    public func results(for query: String) -> [SearchResult] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        let all = snippets()

        if q == "snip" || q.hasPrefix("snip ") {
            return manage(raw: query.trimmingCharacters(in: .whitespacesAndNewlines), all: all)
        }

        guard let text = all[q] else { return [] }
        return [makeResult(trigger: q, text: text)]
    }

    // MARK: snip, snip add, snip remove, snip edit

    private func manage(raw: String, all: [String: String]) -> [SearchResult] {
        // "snip add kdw https://x.dev" -> ["snip", "add", "kdw", "https://x.dev"]; the text keeps its spacing.
        let parts = raw.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true).map(String.init)
        let verb = parts.count > 1 ? parts[1].lowercased() : ""

        switch verb {
        case "edit":
            return [editResult()]
        case "add", "new":
            return addResults(trigger: parts.count > 2 ? parts[2] : nil, text: parts.count > 3 ? parts[3] : nil, all: all)
        case "remove", "rm", "delete", "del":
            let filter = parts.count > 2 ? parts[2].lowercased() : ""
            let rows = all
                .filter { filter.isEmpty || $0.key.contains(filter) }
                .sorted { $0.key < $1.key }
                .prefix(listLimit + 1)
                .map { removeResult(trigger: $0.key, text: $0.value) }
            return rows.isEmpty ? [help("No snippet matches “\(filter)”", "Type snip to see them all")] : Array(rows)
        default:
            let rest = parts.dropFirst().joined(separator: " ").lowercased()
            let matching = all
                .filter { rest.isEmpty || $0.key.contains(rest) || $0.value.lowercased().contains(rest) }
                .sorted { $0.key < $1.key }
                .prefix(listLimit)
                .map { makeResult(trigger: $0.key, text: $0.value) }
            return [editResult()] + matching
        }
    }

    private func addResults(trigger: String?, text: String?, all: [String: String]) -> [SearchResult] {
        guard let trigger else {
            return [help("Add a snippet", "snip add <trigger> <text>, or copy something and type snip add <trigger>")]
        }
        let key = trigger.lowercased()
        let replacing = all[key] != nil
        let verb = replacing ? "Replace" : "Add"
        let add = add, clipboard = clipboard

        if let text {
            return [SearchResult(
                id: "snippet:add:\(key)",
                title: "\(verb) snippet “\(key)”",
                subtitle: text,
                icon: .symbol("plus.square"),
                primary: SearchAction(verb, confirmation: "\(replacing ? "Replaced" : "Added") snippet \(key)") { add(key, text) }
            )]
        }
        // No text typed: use the clipboard, read at the moment you press ↵.
        return [SearchResult(
            id: "snippet:add:\(key)",
            title: "\(verb) snippet “\(key)” from the clipboard",
            subtitle: "Type text after the trigger instead to skip the clipboard",
            icon: .symbol("plus.square.on.square"),
            primary: SearchAction(verb, confirmation: "\(replacing ? "Replaced" : "Added") snippet \(key)") {
                if let value = clipboard()?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty { add(key, value) }
            }
        )]
    }

    private func removeResult(trigger: String, text: String) -> SearchResult {
        let remove = remove
        return SearchResult(
            id: "snippet:remove:\(trigger)",
            title: "Remove snippet “\(trigger)”",
            subtitle: text.split(separator: "\n").first.map(String.init) ?? text,
            icon: .symbol("minus.square"),
            primary: SearchAction("Remove", confirmation: "Removed snippet \(trigger)") { remove(trigger) }
        )
    }

    private func help(_ title: String, _ detail: String) -> SearchResult {
        SearchResult(id: "snippet:help:\(title)", title: title, subtitle: detail,
                     icon: .symbol("questionmark.circle"), primary: SearchAction("") {})
    }

    private func editResult() -> SearchResult {
        let editFile = editFile
        return SearchResult(
            id: "snippet:edit",
            title: "Edit snippets",
            subtitle: "Add: snip add kdw <text>  ·  Remove: snip remove kdw",
            icon: .symbol("square.and.pencil"),
            primary: SearchAction("Open") { editFile() }
        )
    }

    private func makeResult(trigger: String, text: String) -> SearchResult {
        // Placeholders are expanded when the action runs, so the time is when you paste it.
        let now = now, copy = copy, paste = paste
        let preview = SnippetExpander.expand(text, now: now())
        let firstLine = preview.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? preview
        let multiline = preview.contains("\n")
        return SearchResult(
            id: "snippet:\(trigger)",
            title: firstLine,
            subtitle: "Snippet · \(trigger)" + (multiline ? " · multiple lines" : ""),
            icon: .symbol("text.quote"),
            primary: SearchAction("Copy", confirmation: "Copied snippet \(trigger)") {
                copy(SnippetExpander.expand(text, now: now()))
            },
            alternate: SearchAction("Paste") {
                paste(SnippetExpander.expand(text, now: now()))
            }
        )
    }
}
