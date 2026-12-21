import Foundation

/// Quicklinks: a trigger mapped to a URL, kept in `links.json`. The same store as snippets, a different file.
/// An exact trigger shows the link (↵ opens it, ⌘↵ copies the URL). A URL with `%s` takes a search:
/// `yt lofi beats` opens the URL with `lofi beats` filled in. `link`, `link add`, `link remove`, `link edit` manage them.
public struct LinksProvider: SearchProvider {
    public static let starter: [String: String] = [
        "gh": "https://github.com",
        "cal": "https://calendar.google.com",
        "yt": "https://www.youtube.com/results?search_query=%s",
    ]

    private let links: @Sendable () -> [String: String]
    private let open: @MainActor @Sendable (URL) -> Void
    private let copy: @MainActor @Sendable (String) -> Void
    private let editFile: @MainActor @Sendable () -> Void
    private let add: @MainActor @Sendable (String, String) -> Void
    private let remove: @MainActor @Sendable (String) -> Void
    private let listLimit: Int

    public init(links: @escaping @Sendable () -> [String: String],
                listLimit: Int = 7,
                open: @escaping @MainActor @Sendable (URL) -> Void,
                copy: @escaping @MainActor @Sendable (String) -> Void,
                editFile: @escaping @MainActor @Sendable () -> Void,
                add: @escaping @MainActor @Sendable (String, String) -> Void = { _, _ in },
                remove: @escaping @MainActor @Sendable (String) -> Void = { _ in }) {
        self.links = links
        self.listLimit = listLimit
        self.open = open
        self.copy = copy
        self.editFile = editFile
        self.add = add
        self.remove = remove
    }

    /// `github.com` becomes `https://github.com`. Only web links are accepted.
    public static func normalize(_ text: String) -> String? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !t.contains(" ") else { return nil }
        if !t.contains("://") { t = "https://" + t }
        guard let url = URL(string: t.replacingOccurrences(of: "%s", with: "x")),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, host.contains(".") else { return nil }
        return t
    }

    public func results(for query: String) -> [SearchResult] {
        let raw = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let q = raw.lowercased()
        guard !q.isEmpty else { return [] }
        let all = links()

        if q == "link" || q.hasPrefix("link ") { return manage(raw: raw, all: all) }

        let parts = raw.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true).map(String.init)
        guard let trigger = parts.first?.lowercased(), let template = all[trigger] else { return [] }
        let argument = parts.count > 1 ? parts[1] : nil
        return [makeResult(trigger: trigger, template: template, argument: argument)]
    }

    // MARK: Rows

    private static func host(_ template: String) -> String {
        URL(string: template.replacingOccurrences(of: "%s", with: ""))?.host?.replacingOccurrences(of: "www.", with: "") ?? template
    }

    private func makeResult(trigger: String, template: String, argument: String?) -> SearchResult {
        let open = open, copy = copy
        let takesSearch = template.contains("%s")
        let encoded = argument?.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=#"))) ?? ""
        let urlText = template.replacingOccurrences(of: "%s", with: encoded)
        let host = Self.host(template)
        let title: String
        if takesSearch { title = argument.map { "Search \(host) for “\($0)”" } ?? "Search \(host)" } else { title = "Open \(host)" }
        return SearchResult(
            id: "link:\(trigger):\(argument ?? "")",
            title: title,
            subtitle: takesSearch && argument == nil ? "Quicklink · \(trigger) · type a search after it" : "Quicklink · \(trigger)",
            icon: .symbol("link"),
            // Checked again here, not only when adding: the file can be edited by hand.
            primary: SearchAction("Open") { if let url = URL(string: urlText), PrivateFile.isWebURL(url) { open(url) } },
            secondary: SearchAction("Copy URL", confirmation: "Copied URL") { copy(urlText) }
        )
    }

    private func manage(raw: String, all: [String: String]) -> [SearchResult] {
        let parts = raw.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true).map(String.init)
        let verb = parts.count > 1 ? parts[1].lowercased() : ""

        switch verb {
        case "edit":
            return [editResult()]
        case "add", "new":
            return addResults(trigger: parts.count > 2 ? parts[2] : nil, url: parts.count > 3 ? parts[3] : nil, all: all)
        case "remove", "rm", "delete", "del":
            let filter = parts.count > 2 ? parts[2].lowercased() : ""
            let rows = all
                .filter { filter.isEmpty || $0.key.contains(filter) }
                .sorted { $0.key < $1.key }
                .prefix(listLimit + 1)
                .map { removeResult(trigger: $0.key, url: $0.value) }
            return rows.isEmpty ? [help("No quicklink matches “\(filter)”", "Type link to see them all")] : Array(rows)
        default:
            let rest = parts.dropFirst().joined(separator: " ").lowercased()
            let matching = all
                .filter { rest.isEmpty || $0.key.contains(rest) || $0.value.lowercased().contains(rest) }
                .sorted { $0.key < $1.key }
                .prefix(listLimit)
                .map { makeResult(trigger: $0.key, template: $0.value, argument: nil) }
            return [editResult()] + matching
        }
    }

    private func addResults(trigger: String?, url: String?, all: [String: String]) -> [SearchResult] {
        guard let trigger else {
            return [help("Add a quicklink", "link add <trigger> <url>. Use %s in the URL for a search: link add yt youtube.com/results?search_query=%s")]
        }
        guard let url else {
            return [help("Add quicklink “\(trigger.lowercased())”", "Type the URL after it: link add \(trigger.lowercased()) github.com")]
        }
        guard let normalized = Self.normalize(url) else {
            return [help("That is not a web address", "Use something like github.com or https://example.com/search?q=%s")]
        }
        let key = trigger.lowercased()
        let replacing = all[key] != nil
        let verb = replacing ? "Replace" : "Add"
        let add = add
        return [SearchResult(
            id: "link:add:\(key)",
            title: "\(verb) quicklink “\(key)”",
            subtitle: normalized,
            icon: .symbol("plus.square"),
            primary: SearchAction(verb, confirmation: "\(replacing ? "Replaced" : "Added") quicklink \(key)") { add(key, normalized) }
        )]
    }

    private func removeResult(trigger: String, url: String) -> SearchResult {
        let remove = remove
        return SearchResult(
            id: "link:remove:\(trigger)",
            title: "Remove quicklink “\(trigger)”",
            subtitle: url,
            icon: .symbol("minus.square"),
            primary: SearchAction("Remove", confirmation: "Removed quicklink \(trigger)") { remove(trigger) }
        )
    }

    private func help(_ title: String, _ detail: String) -> SearchResult {
        SearchResult(id: "link:help:\(title)", title: title, subtitle: detail,
                     icon: .symbol("questionmark.circle"), primary: SearchAction("") {})
    }

    private func editResult() -> SearchResult {
        let editFile = editFile
        return SearchResult(
            id: "link:edit",
            title: "Edit quicklinks",
            subtitle: "Add: link add gh github.com  ·  Remove: link remove gh",
            icon: .symbol("square.and.pencil"),
            primary: SearchAction("Open") { editFile() }
        )
    }
}
