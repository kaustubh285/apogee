import Foundation

/// `5 km in miles`, `72 f to c`, `10 lb to kg`, `5 km` (to the matching US unit). Shows a card; ↵ copies it.
public struct UnitProvider: SearchProvider {
    private let copy: @MainActor @Sendable (String) -> Void

    public init(copy: @escaping @MainActor @Sendable (String) -> Void) { self.copy = copy }

    private static let pattern = try! NSRegularExpression(
        pattern: #"^(-?[\d,]*\.?\d+)\s*([a-zµμ/]+)(?:\s+(?:to|in|into|as)\s+([a-zµμ/]+)|\s*(?:=|->|→)\s*([a-zµμ/]+))?$"#)

    struct Parsed: Equatable { let amount: Double; let from: String; let to: String? }

    static func parse(_ query: String) -> Parsed? {
        let text = query.lowercased().replacingOccurrences(of: "°", with: "").trimmingCharacters(in: .whitespaces)
        guard let m = pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        func group(_ i: Int) -> String? { Range(m.range(at: i), in: text).map { String(text[$0]) } }
        guard let amountText = group(1), let from = group(2),
              let amount = Double(amountText.replacingOccurrences(of: ",", with: "")) else { return nil }
        return Parsed(amount: amount, from: from, to: group(3) ?? group(4))
    }

    /// Four decimals at most, trailing zeros dropped: `3.1069`, `22.2222`, `1,000`.
    static func format(_ value: Double) -> String {
        let rounded = (value * 10_000).rounded() / 10_000
        return NumberFormat.display(rounded == 0 && value != 0 ? value : rounded)
    }

    public func results(for query: String) -> [SearchResult] {
        guard let parsed = Self.parse(query), let from = UnitTable.units[parsed.from] else { return [] }
        let targetName = parsed.to ?? UnitTable.defaultTarget[parsed.from]
        guard let targetName, let to = UnitTable.units[targetName],
              let value = UnitTable.convert(parsed.amount, from: from, to: to) else { return [] }
        guard from.symbol != to.symbol else { return [] }

        let degrees = to.symbol.hasPrefix("°")
        let answer = degrees ? "\(Self.format(value))\(to.symbol)" : "\(Self.format(value)) \(to.symbol)"
        let source = from.symbol.hasPrefix("°") ? "\(Self.format(parsed.amount))\(from.symbol)" : "\(Self.format(parsed.amount)) \(from.symbol)"
        let copy = copy
        return [SearchResult(
            id: "unit:\(parsed.amount):\(from.symbol):\(to.symbol)",
            title: answer,
            subtitle: "\(source) = \(answer)",
            icon: .symbol("ruler"),
            primary: SearchAction("Copy", confirmation: "Copied \(answer)", keepsQuery: true) { copy(answer) },
            style: .card,
            label: "UNITS"
        )]
    }
}
