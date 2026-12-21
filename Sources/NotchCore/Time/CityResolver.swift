import Foundation

/// Turns a typed city name into a time zone. Names come from the system's time zone
/// identifiers (`Asia/Tokyo` is "tokyo"), plus built-in aliases and your own from settings.
public struct CityResolver: Sendable {
    public struct City: Equatable, Sendable {
        public let label: String
        public let identifier: String
        public var timeZone: TimeZone { TimeZone(identifier: identifier) ?? .gmt }
    }

    static let builtInAliases: [String: String] = [
        "sf": "America/Los_Angeles", "san francisco": "America/Los_Angeles", "la": "America/Los_Angeles",
        "seattle": "America/Los_Angeles", "silicon valley": "America/Los_Angeles", "pst": "America/Los_Angeles", "pt": "America/Los_Angeles",
        "nyc": "America/New_York", "ny": "America/New_York", "new york city": "America/New_York",
        "boston": "America/New_York", "washington": "America/New_York", "dc": "America/New_York",
        "miami": "America/New_York", "est": "America/New_York", "et": "America/New_York",
        "austin": "America/Chicago", "dallas": "America/Chicago", "houston": "America/Chicago", "cst": "America/Chicago",
        "denver": "America/Denver", "mst": "America/Denver",
        "mumbai": "Asia/Kolkata", "bombay": "Asia/Kolkata", "delhi": "Asia/Kolkata", "new delhi": "Asia/Kolkata",
        "bangalore": "Asia/Kolkata", "bengaluru": "Asia/Kolkata", "hyderabad": "Asia/Kolkata",
        "chennai": "Asia/Kolkata", "pune": "Asia/Kolkata", "india": "Asia/Kolkata", "ist": "Asia/Kolkata",
        "uk": "Europe/London", "utc": "UTC", "gmt": "GMT", "cet": "Europe/Paris",
        "dubai": "Asia/Dubai", "hk": "Asia/Hong_Kong", "sg": "Asia/Singapore",
    ]

    private let index: [String: String]   // folded name -> identifier
    private let aliases: [String: String] // folded alias -> identifier

    public init(userAliases: [String: String] = [:]) {
        var idx: [String: String] = [:]
        for id in TimeZone.knownTimeZoneIdentifiers {
            guard let last = id.split(separator: "/").last else { continue }
            idx[Self.fold(String(last).replacingOccurrences(of: "_", with: " "))] = id
        }
        index = idx
        var all = Self.builtInAliases
        for (k, v) in userAliases { all[Self.fold(k)] = v }
        aliases = all.reduce(into: [:]) { $0[Self.fold($1.key)] = $1.value }
    }

    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func city(for name: String) -> City? {
        let key = Self.fold(name)
        guard !key.isEmpty else { return nil }
        if let id = aliases[key], TimeZone(identifier: id) != nil { return City(label: Self.label(key, id), identifier: id) }
        if let id = index[key] { return City(label: Self.label(key, id), identifier: id) }
        // Prefix, shortest name first, so "new y" finds New York.
        if key.count >= 3, let match = index.keys.filter({ $0.hasPrefix(key) }).min(by: { $0.count < $1.count }),
           let id = index[match] {
            return City(label: Self.label(match, id), identifier: id)
        }
        return nil
    }

    /// "tokyo" -> "Tokyo", "sf" -> "SF".
    static func label(_ key: String, _ id: String) -> String {
        key.count <= 3 ? key.uppercased() : key.capitalized
    }

    /// The home city's display name from its identifier, e.g. "Europe/London" -> "London".
    public static func name(ofIdentifier id: String) -> String {
        (id.split(separator: "/").last.map(String.init) ?? id).replacingOccurrences(of: "_", with: " ")
    }
}
