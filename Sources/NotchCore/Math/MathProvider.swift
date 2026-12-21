import Foundation

/// Shows a calculation's answer as a card. ↵ copies the plain number.
public struct MathProvider: SearchProvider {
    private let copy: @MainActor @Sendable (String) -> Void

    public init(copy: @escaping @MainActor @Sendable (String) -> Void) {
        self.copy = copy
    }

    public func results(for query: String) -> [SearchResult] {
        guard let evaluation = MathParser.evaluate(query) else { return [] }
        let plain = NumberFormat.plain(evaluation.value)
        let copy = copy
        let display = NumberFormat.display(evaluation.value)
        let working = evaluation.expression.replacingOccurrences(of: "*", with: " × ").replacingOccurrences(of: "/", with: " ÷ ")
        return [SearchResult(
            id: "math:\(evaluation.expression)",
            title: display,
            subtitle: working,
            icon: .symbol("function"),
            primary: SearchAction("Copy", confirmation: "Copied \(display)", keepsQuery: true) { copy(plain) },
            style: .card,
            label: "CALCULATOR"
        )]
    }
}
