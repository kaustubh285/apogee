import Foundation

/// What a result row shows as its icon. Kept UI-free so providers stay testable.
public enum SearchIcon: Equatable, Sendable {
    case symbol(String)   // SF Symbol name
    case file(String)     // path whose Finder icon is shown (apps)
}

/// Something Return or ⌘Return does for a result.
public struct SearchAction: Sendable {
    /// A short verb for the hint chip and footer: "Open", "Copy", "Reveal".
    public let title: String
    /// When set, the panel stays open for a moment showing this ("Copied 80.00") after the
    /// action runs, then closes. Without it the panel closes first, then the action runs.
    public let confirmation: String?
    /// Whether the query should still be there next time the panel opens (quick answers: yes,
    /// launching an app: no, since that task is done).
    public let keepsQuery: Bool
    public let run: @MainActor @Sendable () -> Void

    public init(_ title: String, confirmation: String? = nil, keepsQuery: Bool = false, run: @escaping @MainActor @Sendable () -> Void) {
        self.title = title
        self.confirmation = confirmation
        self.keepsQuery = keepsQuery
        self.run = run
    }
}

public struct SearchResult: Identifiable, Sendable {
    /// `.card` is for quick answers (math, currency, time): large value, label and footnote.
    /// `.fallback` is the last resort (web search): dropped when anything else matched.
    public enum Style: Sendable { case row, card, fallback }

    public let id: String
    public let title: String
    public let subtitle: String?
    public let icon: SearchIcon
    public let primary: SearchAction
    public let secondary: SearchAction?
    /// Runs on ⌥↵ (for snippets: paste into the app you came from).
    public let alternate: SearchAction?
    public let style: Style
    /// Cards: the small caps label above the value, like "CURRENCY".
    public let label: String?
    /// Cards: the quiet line at the bottom right, like "Rates as of Dec 21, 2026".
    public let footnote: String?
    /// Rows: a header shown above the first row of each section, like "Most launched".
    public let section: String?

    public init(id: String, title: String, subtitle: String? = nil, icon: SearchIcon,
                primary: SearchAction, secondary: SearchAction? = nil, alternate: SearchAction? = nil, style: Style = .row,
                label: String? = nil, footnote: String? = nil, section: String? = nil) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.primary = primary
        self.secondary = secondary
        self.alternate = alternate
        self.style = style
        self.label = label
        self.footnote = footnote
        self.section = section
    }
}
