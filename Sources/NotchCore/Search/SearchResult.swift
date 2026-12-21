import Foundation

/// What a result row shows as its icon. Kept UI-free so providers stay testable.
public enum SearchIcon: Equatable, Sendable {
    case symbol(String)   // SF Symbol name
    case file(String)     // path whose Finder icon is shown (apps)
}

/// Something Return or ⌘Return does for a result.
public struct SearchAction: Sendable {
    public let hint: String
    public let run: @MainActor @Sendable () -> Void

    public init(_ hint: String, run: @escaping @MainActor @Sendable () -> Void) {
        self.hint = hint
        self.run = run
    }
}

public struct SearchResult: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let icon: SearchIcon
    public let primary: SearchAction
    public let secondary: SearchAction?

    public init(id: String, title: String, subtitle: String? = nil, icon: SearchIcon,
                primary: SearchAction, secondary: SearchAction? = nil) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.primary = primary
        self.secondary = secondary
    }
}
