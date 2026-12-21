import Foundation

/// `time tokyo`, `time in new york`, `time tokyo, sf`. Shows local time, the day offset
/// and the gap from your home city. Plain `time` shows home.
public struct TimeProvider: SearchProvider {
    private let settings: @Sendable () -> Settings
    private let now: @Sendable () -> Date
    private let copy: @MainActor @Sendable (String) -> Void

    public init(settings: @escaping @Sendable () -> Settings,
                now: @escaping @Sendable () -> Date = { Date() },
                copy: @escaping @MainActor @Sendable (String) -> Void) {
        self.settings = settings
        self.now = now
        self.copy = copy
    }

    /// The city names after `time` / `time in`, or nil if this is not a time query.
    static func parse(_ query: String) -> [String]? {
        var text = query.lowercased().trimmingCharacters(in: .whitespaces)
        guard text == "time" || text.hasPrefix("time ") else { return nil }
        text = String(text.dropFirst(4)).trimmingCharacters(in: .whitespaces)
        if text == "in" { text = "" }
        if text.hasPrefix("in ") { text = String(text.dropFirst(3)) }
        return text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    public func results(for query: String) -> [SearchResult] {
        guard let names = Self.parse(query) else { return [] }
        let s = settings()
        let resolver = CityResolver(userAliases: s.cityAliases)
        let homeZone = TimeZone(identifier: s.homeTimeZone) ?? .current
        let homeName = CityResolver.name(ofIdentifier: s.homeTimeZone)

        let cities: [CityResolver.City] = names.isEmpty
            ? [CityResolver.City(label: homeName, identifier: homeZone.identifier)]
            : names.compactMap(resolver.city(for:))
        let date = now()
        let card = cities.count == 1
        return cities.map { result(for: $0, at: date, home: homeZone, homeName: homeName, card: card) }
    }

    private func result(for city: CityResolver.City, at date: Date, home: TimeZone, homeName: String, card: Bool) -> SearchResult {
        let zone = city.timeZone
        let clock = Self.format("h:mm a", zone, date)
        let day = Self.format("EEE, MMM d", zone, date)

        let secondsPerDay = 86_400.0
        let t = date.timeIntervalSince1970
        let dayDiff = Int(floor((t + Double(zone.secondsFromGMT(for: date))) / secondsPerDay)
                          - floor((t + Double(home.secondsFromGMT(for: date))) / secondsPerDay))
        let dayWord = switch dayDiff { case 0: "today"; case 1: "tomorrow"; case -1: "yesterday"; default: "" }

        let gap = zone.secondsFromGMT(for: date) - home.secondsFromGMT(for: date)
        let isHome = zone.identifier == home.identifier && city.label == homeName
        let when = dayWord.isEmpty ? day : "\(dayWord.capitalized), \(day)"
        let gapText = isHome ? nil : Self.describe(gap: gap, home: homeName)

        let copy = copy
        let id = "time:\(city.identifier):\(city.label)"
        let action = SearchAction("Copy", confirmation: "Copied \(clock)", keepsQuery: true) { copy(clock) }
        if card {
            return SearchResult(
                id: id, title: clock,
                subtitle: [gapText, dayWord.isEmpty ? day : dayWord].compactMap { $0 }.joined(separator: "  ·  "),
                icon: .symbol("clock"), primary: action, style: .card,
                label: "TIME · \(city.label.uppercased())",
                footnote: isHome ? nil : "\(Self.format("EEE, MMM d, h:mm a", home, date)) for you"
            )
        }
        return SearchResult(
            id: id, title: clock,
            subtitle: ([city.label, when] + [gapText].compactMap { $0 }).joined(separator: " · "),
            icon: .symbol("clock"), primary: action, style: .row
        )
    }

    /// "+9 h from London", "−5 h from London", "+5 h 30 m from London", as in the design.
    static func describe(gap seconds: Int, home: String) -> String {
        if seconds == 0 { return "same time as \(home)" }
        let a = abs(seconds)
        let h = a / 3600, m = (a % 3600) / 60
        let amount = m == 0 ? "\(h) h" : (h == 0 ? "\(m) m" : "\(h) h \(m) m")
        return "\(seconds > 0 ? "+" : "−")\(amount) from \(home)"
    }

    private static func format(_ pattern: String, _ zone: TimeZone, _ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = zone
        f.dateFormat = pattern
        return f.string(from: date)
    }
}
