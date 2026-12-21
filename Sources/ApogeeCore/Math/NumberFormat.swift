import Foundation

enum NumberFormat {
    private static let locale = Locale(identifier: "en_US")

    private static func formatter(grouping: Bool, fractionDigits: ClosedRange<Int>) -> NumberFormatter {
        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = .decimal
        f.usesGroupingSeparator = grouping
        f.minimumFractionDigits = fractionDigits.lowerBound
        f.maximumFractionDigits = fractionDigits.upperBound
        return f
    }

    /// For display: `1,024`, `0.3`. Very large or tiny values use scientific notation.
    static func display(_ value: Double) -> String {
        if value != 0, abs(value) >= 1e15 || abs(value) < 1e-9 { return scientific(value) }
        return formatter(grouping: true, fractionDigits: 0...10).string(from: NSNumber(value: value)) ?? "\(value)"
    }

    /// For the clipboard: no grouping, so it pastes into a spreadsheet or code.
    static func plain(_ value: Double) -> String {
        if value != 0, abs(value) >= 1e15 || abs(value) < 1e-9 { return scientific(value) }
        return formatter(grouping: false, fractionDigits: 0...10).string(from: NSNumber(value: value)) ?? "\(value)"
    }

    /// Money: grouped, always two decimals (more for tiny amounts).
    static func money(_ value: Double) -> String {
        let digits = abs(value) < 0.01 && value != 0 ? 6 : 2
        return formatter(grouping: true, fractionDigits: 2...digits).string(from: NSNumber(value: value)) ?? "\(value)"
    }

    static func plainMoney(_ value: Double) -> String {
        let digits = abs(value) < 0.01 && value != 0 ? 6 : 2
        return formatter(grouping: false, fractionDigits: 2...digits).string(from: NSNumber(value: value)) ?? "\(value)"
    }

    private static func scientific(_ value: Double) -> String {
        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = .scientific
        f.maximumSignificantDigits = 8
        return f.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}
