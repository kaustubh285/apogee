import Foundation

/// Asks every provider on each keystroke and merges the answers in provider order
/// (the order of `providers` is the resolution order).
@MainActor
public final class SearchViewModel: ObservableObject {
    @Published public var query = "" {
        didSet { if query != oldValue { refresh() } }
    }
    @Published public private(set) var results: [SearchResult] = []
    @Published public private(set) var selection = 0

    public let providers: [any SearchProvider]
    public let maxResults: Int
    /// Called after a result runs, so the host can close the panel first.
    public var onDismiss: (() -> Void)?

    public init(providers: [any SearchProvider], maxResults: Int = 8) {
        self.providers = providers
        self.maxResults = maxResults
        refresh()
    }

    public func refresh() {
        var seen = Set<String>()
        var merged: [SearchResult] = []
        for provider in providers {
            for result in provider.results(for: query) where seen.insert(result.id).inserted {
                merged.append(result)
            }
        }
        results = Array(merged.prefix(maxResults))
        selection = 0
    }

    /// Clears the field for the next time the panel opens.
    public func reset() {
        query = ""
        refresh()
    }

    public var selectedResult: SearchResult? {
        results.indices.contains(selection) ? results[selection] : nil
    }

    public func moveDown() {
        guard !results.isEmpty else { return }
        selection = (selection + 1) % results.count
    }

    public func moveUp() {
        guard !results.isEmpty else { return }
        selection = (selection - 1 + results.count) % results.count
    }

    public func select(_ index: Int) {
        if results.indices.contains(index) { selection = index }
    }

    public func runPrimary() { run(selectedResult?.primary) }
    public func runSecondary() { run(selectedResult?.secondary) }

    private func run(_ action: SearchAction?) {
        guard let action else { return }
        // Close first, then act, so focus is back in the previous app.
        onDismiss?()
        action.run()
    }
}
