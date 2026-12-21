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
    /// Set while a quick answer shows "Copied …" before the panel closes.
    @Published public private(set) var confirmation: String?
    /// The result whose risky action is armed ("press ↵ again").
    @Published public private(set) var armedID: String?
    public var armDuration: TimeInterval = 3
    private var armWork: DispatchWorkItem?

    public let providers: [any SearchProvider]
    public let maxResults: Int
    /// Called after a result runs, so the host can close the panel first.
    public var onDismiss: (() -> Void)?
    /// How long the confirmation shows before the panel closes.
    public var confirmationDelay: TimeInterval = 0.6
    private var confirmationWork: DispatchWorkItem?
    /// False once an action that finishes the task has run (an app launch, a web search).
    /// Dismissing without running anything, or copying a quick answer, keeps it true.
    public private(set) var queryShouldSurvive = true

    public init(providers: [any SearchProvider], maxResults: Int = 8) {
        self.providers = providers
        self.maxResults = maxResults
        refresh()
    }

    /// Recomputes the results. With `keepSelection` the highlighted row stays put (used when
    /// live data changes under the panel, like a slider moving or headphones connecting).
    public func refresh(keepSelection: Bool = false) {
        let previousID = keepSelection ? selectedResult?.id : nil
        var seen = Set<String>()
        var merged: [SearchResult] = []
        for provider in providers {
            for result in provider.results(for: query) where seen.insert(result.id).inserted {
                merged.append(result)
            }
        }
        // Fallbacks (web search) only show when nothing else matched.
        if merged.contains(where: { $0.style != .fallback }) {
            merged.removeAll { $0.style == .fallback }
        }
        results = Array(merged.prefix(maxResults))
        selection = previousID.flatMap { id in results.firstIndex { $0.id == id } } ?? 0
        if let armedID, !results.contains(where: { $0.id == armedID }) { disarm() }
    }

    /// Clears the field for the next time the panel opens.
    public func reset() {
        confirmationWork?.cancel()
        confirmationWork = nil
        confirmation = nil
        disarm()
        queryShouldSurvive = true
        query = ""
        refresh()
    }

    /// True when the query matched nothing and only the fallback is left.
    public var hasNoMatches: Bool { Self.isNoMatch(query: query, results: results) }

    /// Static so callers reacting to `$results` (which fires before the value is stored) can pass the new list.
    public static func isNoMatch(query: String, results: [SearchResult]) -> Bool {
        !query.trimmingCharacters(in: .whitespaces).isEmpty && !results.isEmpty && results.allSatisfy { $0.style == .fallback }
    }

    public struct KeyHint: Equatable, Sendable {
        public let key: String
        public let label: String
        public init(_ key: String, _ label: String) { self.key = key; self.label = label }
    }

    /// The footer's key hints for the current selection.
    public var footerKeys: [KeyHint] {
        if let confirmation { return [KeyHint("✓", confirmation)] }
        guard let result = selectedResult else { return [KeyHint("esc", "Close")] }
        if armedID == result.id, let message = result.primary.armMessage ?? result.secondary?.armMessage {
            return [KeyHint("↵", message), KeyHint("esc", "Cancel")]
        }
        var keys: [KeyHint] = []
        if results.count > 1 { keys.append(KeyHint("↑↓", "Navigate")) }
        if result.slider != nil { keys.append(KeyHint("← →", "Adjust")) }
        if !result.primary.title.isEmpty { keys.append(KeyHint("↵", result.primary.title)) }
        if let secondary = result.secondary { keys.append(KeyHint("⌘↵", secondary.title)) }
        if let alternate = result.alternate { keys.append(KeyHint("⌥↵", alternate.title)) }
        keys.append(KeyHint("esc", "Close"))
        return keys
    }

    public var selectedResult: SearchResult? {
        results.indices.contains(selection) ? results[selection] : nil
    }

    public func moveDown() {
        guard !results.isEmpty else { return }
        disarm()
        selection = (selection + 1) % results.count
    }

    public func moveUp() {
        guard !results.isEmpty else { return }
        disarm()
        selection = (selection - 1 + results.count) % results.count
    }

    public func select(_ index: Int) {
        if results.indices.contains(index), selection != index { disarm() }
        if results.indices.contains(index) { selection = index }
    }

    /// ← / → on a row with a slider. Returns false when the row has none (so the key is left
    /// to the text field).
    @discardableResult
    public func adjust(by direction: Int) -> Bool {
        guard let slider = selectedResult?.slider else { return false }
        slider.change(min(max(slider.value + Double(direction) * slider.step, 0), 1))
        refresh(keepSelection: true)
        return true
    }

    private func disarm() {
        armWork?.cancel()
        armWork = nil
        armedID = nil
    }

    public func runPrimary() { run(selectedResult?.primary) }
    public func runSecondary() { run(selectedResult?.secondary) }
    public func runAlternate() { run(selectedResult?.alternate) }

    private func run(_ action: SearchAction?) {
        guard let action, confirmation == nil, let result = selectedResult else { return }

        // Risky actions: the first press arms, the second (same row, within a few seconds) acts.
        if let message = action.armMessage, armedID != result.id {
            _ = message
            armedID = result.id
            let work = DispatchWorkItem { [weak self] in self?.disarm() }
            armWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + armDuration, execute: work)
            return
        }
        disarm()
        queryShouldSurvive = action.keepsQuery

        if let perform = action.perform {
            showConfirmation(perform())
        } else if let message = action.confirmation {
            // Act now, show the confirmation, close shortly after.
            action.run()
            showConfirmation(message)
        } else {
            // Close first, then act, so focus is back in the previous app.
            onDismiss?()
            action.run()
        }
    }

    private func showConfirmation(_ message: String) {
        confirmation = message
        let work = DispatchWorkItem { [weak self] in self?.onDismiss?() }
        confirmationWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + confirmationDelay, execute: work)
    }
}
