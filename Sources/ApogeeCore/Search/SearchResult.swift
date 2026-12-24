import Foundation

/// What a result row shows as its icon. Kept UI-free so providers stay testable.
public enum SearchIcon: Equatable, Sendable {
    case symbol(String)   // SF Symbol name
    case file(String)     // path whose Finder icon is shown (apps)
    case claude           // the Claude spark on a clay tile
}

/// A slider inside a row (volume). `value` is 0...1; `change` applies a new value.
public struct SearchSlider: Sendable {
    public let value: Double
    public let step: Double
    public let change: @MainActor @Sendable (Double) -> Void

    public init(value: Double, step: Double = 0.05, change: @escaping @MainActor @Sendable (Double) -> Void) {
        self.value = min(max(value, 0), 1)
        self.step = step
        self.change = change
    }
}

/// Extra controls shown at the right of a row, from the design's command rows.
public enum SearchAccessory: Sendable {
    case slider(SearchSlider)
    case value(String)                                // "40%", "12%"
    case battery(fraction: Double?, text: String)     // a small battery glyph and "82%"
    case pill(String, prominent: Bool)                // "Connect", "Disconnect"
    case badge(String, emphasized: Bool)              // a small status tag: "Needs you", "Working"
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
    /// For risky actions (quitting a process): the first ↵ only arms it and shows this message,
    /// a second ↵ within a few seconds runs it.
    public let armMessage: String?
    /// Like `run`, but returns the confirmation to show once it has run ("Quit Safari" or
    /// "Not permitted"). Used when the outcome is only known after acting.
    public let perform: (@MainActor @Sendable () -> String)?
    public let run: @MainActor @Sendable () -> Void

    public init(_ title: String, confirmation: String? = nil, keepsQuery: Bool = false, run: @escaping @MainActor @Sendable () -> Void) {
        self.title = title
        self.confirmation = confirmation
        self.keepsQuery = keepsQuery
        self.armMessage = nil
        self.perform = nil
        self.run = run
    }

    private init(title: String, armMessage: String?, perform: @escaping @MainActor @Sendable () -> String) {
        self.title = title
        self.confirmation = nil
        self.keepsQuery = false
        self.armMessage = armMessage
        self.perform = perform
        self.run = { _ = perform() }
    }

    /// An action that returns its own confirmation, optionally behind a two-step arm.
    public static func performing(_ title: String, armed armMessage: String? = nil,
                                  _ perform: @escaping @MainActor @Sendable () -> String) -> SearchAction {
        SearchAction(title: title, armMessage: armMessage, perform: perform)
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
    public let accessories: [SearchAccessory]
    /// Cards: the small caps label above the value, like "CURRENCY".
    public let label: String?
    /// Cards: the quiet line at the bottom right, like "Rates as of Dec 21, 2026".
    public let footnote: String?
    /// Rows: a header shown above the first row of each section, like "Most launched".
    public let section: String?

    public var slider: SearchSlider? {
        for accessory in accessories { if case .slider(let s) = accessory { return s } }
        return nil
    }

    public init(id: String, title: String, subtitle: String? = nil, icon: SearchIcon,
                primary: SearchAction, secondary: SearchAction? = nil, alternate: SearchAction? = nil, style: Style = .row,
                label: String? = nil, footnote: String? = nil, section: String? = nil,
                accessories: [SearchAccessory] = []) {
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
        self.accessories = accessories
    }
}
