import Foundation

/// A provider turns a query into results. It must be pure and fast: no UI, no
/// blocking I/O, so it can be unit tested and called on every keystroke.
public protocol SearchProvider: Sendable {
    func results(for query: String) -> [SearchResult]
}

/// Placeholder used while the launcher is being built: echoes the query back.
public struct EchoProvider: SearchProvider {
    public init() {}

    public func results(for query: String) -> [SearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return [SearchResult(
            id: "echo:\(trimmed)",
            title: trimmed,
            subtitle: "Echo",
            icon: .symbol("text.cursor"),
            primary: SearchAction("↵ Copy") {}
        )]
    }
}
