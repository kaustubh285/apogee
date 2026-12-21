import Foundation

/// App launcher results: fuzzy matched, ranked by match tier, then launch count.
/// With an empty query it shows the most launched apps.
public struct AppsProvider: SearchProvider {
    private let apps: @Sendable () -> [AppEntry]
    private let counts: LaunchCounts
    private let open: @MainActor @Sendable (AppEntry) -> Void
    private let reveal: @MainActor @Sendable (AppEntry) -> Void
    private let emptyQueryLimit: Int

    public init(apps: @escaping @Sendable () -> [AppEntry],
                counts: LaunchCounts,
                emptyQueryLimit: Int = 8,
                open: @escaping @MainActor @Sendable (AppEntry) -> Void,
                reveal: @escaping @MainActor @Sendable (AppEntry) -> Void) {
        self.apps = apps
        self.counts = counts
        self.emptyQueryLimit = emptyQueryLimit
        self.open = open
        self.reveal = reveal
    }

    public func results(for query: String) -> [SearchResult] {
        let all = apps()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)

        let ranked: [AppEntry]
        if trimmed.isEmpty {
            let counted: [(app: AppEntry, count: Int)] = all.map { (app: $0, count: counts.count(for: $0.id)) }
            let sorted = counted.sorted { x, y in
                if x.count != y.count { return x.count > y.count }
                return x.app.name.localizedCaseInsensitiveCompare(y.app.name) == .orderedAscending
            }
            ranked = sorted.prefix(emptyQueryLimit).map { $0.app }
        } else {
            ranked = all
                .compactMap { app -> (app: AppEntry, tier: MatchTier, count: Int)? in
                    guard let tier = FuzzyMatch.tier(query: trimmed, in: app.name) else { return nil }
                    return (app: app, tier: tier, count: counts.count(for: app.id))
                }
                .sorted { a, b in
                    if a.tier != b.tier { return a.tier > b.tier }
                    if a.count != b.count { return a.count > b.count }
                    if a.app.name.count != b.app.name.count { return a.app.name.count < b.app.name.count }
                    return a.app.name.localizedCaseInsensitiveCompare(b.app.name) == .orderedAscending
                }
                .map { $0.app }
        }
        let section = trimmed.isEmpty ? "Most launched" : nil
        return ranked.map { makeResult($0, section: section) }
    }

    private func makeResult(_ app: AppEntry, section: String?) -> SearchResult {
        let counts = counts, open = open, reveal = reveal
        return SearchResult(
            id: "app:\(app.id)",
            title: app.name,
            subtitle: (app.path as NSString).deletingLastPathComponent,
            icon: .file(app.path),
            primary: SearchAction("Open") {
                counts.record(app.id)
                open(app)
            },
            secondary: SearchAction("Reveal") { reveal(app) },
            section: section
        )
    }
}
