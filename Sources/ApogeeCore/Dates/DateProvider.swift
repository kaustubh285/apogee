import Foundation

/// Date math as quick answers: a bare date (`dec 25`, `jan 1 2026`) shows how many days away it is,
/// and `in 3 weeks`, `2 months ago`, `10 days from now` show the date that lands on.
public struct DateProvider: SearchProvider {
    private let copy: @MainActor @Sendable (String) -> Void
    private let now: @Sendable () -> Date
    private let calendar: Calendar

    public init(calendar: Calendar = .current,
                now: @escaping @Sendable () -> Date = { Date() },
                copy: @escaping @MainActor @Sendable (String) -> Void) {
        self.calendar = calendar
        self.now = now
        self.copy = copy
    }

    private static let months: [String: Int] = {
        var m: [String: Int] = [:]
        let names = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
        for (i, name) in names.enumerated() {
            m[name] = i + 1
            m[String(name.prefix(3))] = i + 1
        }
        m["sept"] = 9
        return m
    }()

    // MARK: Parsing a date

    /// A date written the way people type it. A missing year is left nil so the caller can pick the next or last one.
    struct Written: Equatable { let year: Int?; let month: Int; let day: Int }

    /// Whole-string regex match; returns the capture groups (nil for groups that did not take part).
    private static func match(_ pattern: String, _ text: String) -> [String?]? {
        guard let re = try? NSRegularExpression(pattern: "^(?:" + pattern + ")$"),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<m.numberOfRanges).map { Range(m.range(at: $0), in: text).map { String(text[$0]) } }
    }

    static func parseDate(_ text: String) -> Written? {
        let t = text.lowercased().replacingOccurrences(of: ",", with: " ")
            .split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        func int(_ s: String?) -> Int? { s.flatMap { Int($0) } }

        // 2026-12-25
        if let g = match(#"(\d{4})-(\d{1,2})-(\d{1,2})"#, t), let y = int(g[0]), let mo = int(g[1]), let d = int(g[2]) {
            return valid(y, mo, d)
        }
        // 12/25/2026, 12/25/26 (US order). A bare 12/25 is left to the calculator, which reads it as a division.
        if let g = match(#"(\d{1,2})/(\d{1,2})/(\d{2}|\d{4})"#, t), let mo = int(g[0]), let d = int(g[1]) {
            var y = int(g[2])
            if let v = y, v < 100 { y = 2000 + v }
            return valid(y, mo, d)
        }
        // dec 25, december 25 2026, dec 25th
        if let g = match(#"([a-z]+) (\d{1,2})(?:st|nd|rd|th)?(?: (\d{4}))?"#, t), let name = g[0], let mo = months[name], let d = int(g[1]) {
            return valid(int(g[2]), mo, d)
        }
        // 25 dec, 25th dec 2026
        if let g = match(#"(\d{1,2})(?:st|nd|rd|th)? ([a-z]+)(?: (\d{4}))?"#, t), let name = g[1], let mo = months[name], let d = int(g[0]) {
            return valid(int(g[2]), mo, d)
        }
        return nil
    }

    private static func valid(_ year: Int?, _ month: Int, _ day: Int) -> Written? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        return Written(year: year, month: month, day: day)
    }

    // MARK: Queries

    private enum Query {
        case date(Written)
        case offset(value: Int, unit: Calendar.Component, past: Bool)
    }

    private static func parseQuery(_ query: String) -> Query? {
        let t = query.lowercased().split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        if let written = parseDate(t) { return .date(written) }

        func unit(_ s: String) -> Calendar.Component? {
            switch s.hasSuffix("s") ? String(s.dropLast()) : s {
            case "day": .day; case "week": .weekOfYear; case "month": .month; case "year": .year; default: nil
            }
        }
        if let g = match(#"in (\d+) (days?|weeks?|months?|years?)"#, t), let n = int(g[0]), let u = g[1].flatMap(unit) {
            return .offset(value: n, unit: u, past: false)
        }
        if let g = match(#"(\d+) (days?|weeks?|months?|years?) (from now|ago)"#, t), let n = int(g[0]), let u = g[1].flatMap(unit) {
            return .offset(value: n, unit: u, past: g[2] == "ago")
        }
        return nil
    }

    private static func int(_ s: String?) -> Int? { s.flatMap { Int($0) } }

    // MARK: Results

    private func card(id: String, title: String, subtitle: String) -> SearchResult {
        let copy = copy
        return SearchResult(
            id: id, title: title, subtitle: subtitle, icon: .symbol("calendar"),
            primary: SearchAction("Copy", confirmation: "Copied \(title)", keepsQuery: true) { copy(title) },
            style: .card, label: "DATE"
        )
    }

    private func format(_ date: Date, pattern: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.dateFormat = pattern
        return f.string(from: date)
    }

    /// Resolves a written date to a day. With no year, `until` picks the next one and `since` the last one.
    private func resolve(_ w: Written, today: Date, future: Bool) -> Date? {
        var c = DateComponents(year: w.year ?? calendar.component(.year, from: today), month: w.month, day: w.day)
        guard var date = calendar.date(from: c),
              calendar.component(.day, from: date) == w.day else { return nil }   // rejects Feb 30
        if w.year == nil {
            if future, date < today { c.year! += 1; date = calendar.date(from: c) ?? date }
            if !future, date > today { c.year! -= 1; date = calendar.date(from: c) ?? date }
        }
        return date
    }

    public func results(for query: String) -> [SearchResult] {
        guard let parsed = Self.parseQuery(query) else { return [] }
        let today = calendar.startOfDay(for: now())

        switch parsed {
        case .date(let written):
            // Without a year it is the next one, so `dec 25` is always ahead of you.
            guard let target = resolve(written, today: today, future: true) else { return [] }
            let n = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: target)).day ?? 0
            let when = format(target, pattern: "EEE, MMM d, yyyy")
            let days = abs(n) == 1 ? "1 day" : "\(abs(n)) days"
            switch n {
            case 0: return [card(id: "date:\(when)", title: "Today", subtitle: when)]
            case 1...: return [card(id: "date:\(when)", title: days, subtitle: "until " + when)]
            default: return [card(id: "date:\(when)", title: days + " ago", subtitle: when)]
            }

        case .offset(let value, let unit, let past):
            guard let date = calendar.date(byAdding: unit, value: past ? -value : value, to: today) else { return [] }
            let title = format(date, pattern: "EEE, MMM d, yyyy")
            return [card(id: "date:offset:\(title)", title: title, subtitle: past ? "\(value) \(Self.describe(unit, value)) ago" : "in \(value) \(Self.describe(unit, value))")]
        }
    }

    private static func describe(_ unit: Calendar.Component, _ n: Int) -> String {
        let base: String
        switch unit { case .weekOfYear: base = "week"; case .month: base = "month"; case .year: base = "year"; default: base = "day" }
        return n == 1 ? base : base + "s"
    }
}
