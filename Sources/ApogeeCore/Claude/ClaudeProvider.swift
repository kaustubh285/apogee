import Foundation

/// Claude Code sessions as rows: above everything else in the empty launcher, and for `claude` or a project name.
/// ↵ brings the session's app forward, ⌘↵ dismisses the row.
public struct ClaudeProvider: SearchProvider {
    private let sessions: @Sendable () -> [ClaudeSession]
    private let jump: @MainActor @Sendable (ClaudeSession) -> Void
    private let dismiss: @MainActor @Sendable (String) -> Void
    private let openSettings: @MainActor @Sendable () -> Void
    private let hooksInstalled: @Sendable () -> Bool
    private let now: @Sendable () -> Date
    private let limit: Int

    public init(sessions: @escaping @Sendable () -> [ClaudeSession],
                jump: @escaping @MainActor @Sendable (ClaudeSession) -> Void,
                dismiss: @escaping @MainActor @Sendable (String) -> Void,
                openSettings: @escaping @MainActor @Sendable () -> Void,
                hooksInstalled: @escaping @Sendable () -> Bool = { true },
                now: @escaping @Sendable () -> Date = { Date() },
                limit: Int = 3) {
        self.sessions = sessions
        self.jump = jump
        self.dismiss = dismiss
        self.openSettings = openSettings
        self.hooksInstalled = hooksInstalled
        self.now = now
        self.limit = limit
    }

    public func results(for query: String) -> [SearchResult] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let all = ClaudeSession.sorted(sessions())

        if q.isEmpty { return rows(Array(all.prefix(limit))) }
        guard q.count >= 3 else { return [] }

        if "claude".hasPrefix(q) {
            if all.isEmpty { return [emptyRow()] }
            return rows(Array(all.prefix(5)))
        }
        let matching = all.filter { $0.project.lowercased().contains(q) || ($0.title?.lowercased().contains(q) ?? false) }
        return rows(Array(matching.prefix(3)))
    }

    private func rows(_ list: [ClaudeSession]) -> [SearchResult] {
        let date = now()
        return list.enumerated().map { index, session in
            let needs = session.state == .needsYou
            return SearchResult(
                id: "claude-" + session.id,
                title: session.displayTitle,
                subtitle: session.subtitle(now: date),
                icon: .claude,
                primary: SearchAction("Jump") { [jump] in jump(session) },
                secondary: SearchAction("Dismiss") { [dismiss] in dismiss(session.id) },
                section: index == 0 ? "Claude" : nil,
                accessories: [.badge(session.state.label, emphasized: needs)])
        }
    }

    private func emptyRow() -> SearchResult {
        let installed = hooksInstalled()
        return SearchResult(
            id: "claude-none",
            title: "No Claude Code sessions yet",
            subtitle: installed ? "They appear here once a session starts" : "Install the hooks in Settings to see them here",
            icon: .claude,
            primary: SearchAction(installed ? "Close" : "Open Settings") { [openSettings, installed] in if !installed { openSettings() } },
            section: "Claude")
    }
}
