import Foundation

/// `100 usd to gbp`, `50 eur in inr`, `$20 to eur`, and `100 usd` (converts to your home currency).
public struct CurrencyProvider: SearchProvider {
    private let rates: @Sendable () -> RateTable?
    private let settings: @Sendable () -> Settings
    private let copy: @MainActor @Sendable (String) -> Void
    private let isOffline: @Sendable () -> Bool

    /// `isOffline` is true when the last attempt to refresh the rates failed, so the card can say it is using cached ones.
    public init(rates: @escaping @Sendable () -> RateTable?,
                settings: @escaping @Sendable () -> Settings,
                isOffline: @escaping @Sendable () -> Bool = { false },
                copy: @escaping @MainActor @Sendable (String) -> Void) {
        self.rates = rates
        self.settings = settings
        self.isOffline = isOffline
        self.copy = copy
    }

    struct Parsed: Equatable {
        let amount: Double
        let from: String
        let to: String?
    }

    private static let symbols: [Character: String] = ["$": "USD", "€": "EUR", "£": "GBP", "¥": "JPY", "₹": "INR"]

    // amount, code, then an optional connector and target code
    private static let pattern = try! NSRegularExpression(
        pattern: #"^([\d,]*\.?\d+)\s*([a-z]{3})(?:\s*(?:to|in|into|=|->|→)\s*([a-z]{3}))?$"#)

    static func parse(_ query: String) -> Parsed? {
        var text = query.lowercased().trimmingCharacters(in: .whitespaces)
        var symbolCode: String?
        if let first = text.first, let code = symbols[first] {
            symbolCode = code.lowercased()
            text.removeFirst()
            text = text.trimmingCharacters(in: .whitespaces)
        }
        if let symbolCode {
            // "$20 to eur" or "$20": the symbol supplies the source code.
            text = text.replacingOccurrences(of: #"^([\d,]*\.?\d+)"#, with: "$1 \(symbolCode)", options: .regularExpression)
        }
        let range = NSRange(text.startIndex..., in: text)
        guard let m = pattern.firstMatch(in: text, range: range) else { return nil }
        func group(_ i: Int) -> String? {
            Range(m.range(at: i), in: text).map { String(text[$0]) }
        }
        guard let amountText = group(1), let from = group(2),
              let amount = Double(amountText.replacingOccurrences(of: ",", with: "")) else { return nil }
        return Parsed(amount: amount, from: from.uppercased(), to: group(3)?.uppercased())
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "MMM d, yyyy"
        return f
    }()

    public func results(for query: String) -> [SearchResult] {
        guard let parsed = Self.parse(query) else { return [] }
        let to = parsed.to ?? settings().homeCurrency
        guard parsed.from != to else { return [] }

        guard let table = rates() else {
            // A real currency query, but nothing cached and no network yet.
            return [SearchResult(
                id: "currency:unavailable",
                title: "No rates yet",
                subtitle: "Rates download once a day when you are online",
                icon: .symbol("arrow.triangle.2.circlepath"),
                primary: SearchAction("") {},
                style: .card,
                label: "CURRENCY"
            )]
        }
        guard let value = table.convert(parsed.amount, from: parsed.from, to: to),
              let unit = table.rate(from: parsed.from, to: to) else { return [] }

        let copy = copy
        let big = Self.display(value, code: to)
        let old = Date().timeIntervalSince(table.asOf) > 3 * 86_400
        let date = Self.dateFormatter.string(from: table.asOf)
        let note = isOffline() ? "Cached rates from \(date) · offline" : (old ? "Old rates from \(date)" : "Rates as of \(date)")
        return [SearchResult(
            id: "currency:\(parsed.amount):\(parsed.from):\(to)",
            title: big,
            subtitle: "\(NumberFormat.display(parsed.amount)) \(parsed.from)  ·  1 \(parsed.from) = \(NumberFormat.display(roundedRate(unit))) \(to)",
            icon: .symbol("dollarsign.arrow.circlepath"),
            primary: SearchAction("Copy", confirmation: "Copied \(big)", keepsQuery: true) { copy(big) },
            style: .card,
            label: "CURRENCY",
            footnote: note
        )]
    }

    private static let currencySymbols = ["USD": "$", "GBP": "£", "EUR": "€", "JPY": "¥", "INR": "₹"]

    /// "£80.00" for common currencies, "1,234.50 CHF" for the rest.
    static func display(_ value: Double, code: String) -> String {
        if let symbol = currencySymbols[code] { return symbol + NumberFormat.money(value) }
        return "\(NumberFormat.money(value)) \(code)"
    }

    /// Four significant-ish digits for the rate line.
    private func roundedRate(_ rate: Double) -> Double {
        let digits = rate >= 100 ? 2 : rate >= 1 ? 4 : 6
        let p = pow(10, Double(digits))
        return (rate * p).rounded() / p
    }
}
