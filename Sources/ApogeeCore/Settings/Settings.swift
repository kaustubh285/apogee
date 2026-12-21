import Foundation

/// User settings, stored as plain JSON in Application Support. Missing keys fall back
/// to defaults, so the file can be edited by hand and old files keep working.
public struct Settings: Codable, Equatable, Sendable {
    /// `100 usd` with no target converts to this.
    public var homeCurrency = "GBP"
    /// Time zone identifier used for the "gap from home" in `time` answers.
    public var homeTimeZone = "Europe/London"
    /// Extra city names, for example `"sf": "America/Los_Angeles"`.
    public var cityAliases: [String: String] = [:]
    /// Where the web search fallback goes. `%s` is replaced by the encoded query.
    public var webSearchURL = "https://www.google.com/search?q=%s"

    /// Reopening the launcher within this many seconds brings back the last query (selected,
    /// so typing replaces it). 0 turns it off.
    public var rememberQuerySeconds: Double = 90

    public init() {}

    private enum CodingKeys: String, CodingKey { case homeCurrency, homeTimeZone, cityAliases, webSearchURL, rememberQuerySeconds }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings()
        homeCurrency = try c.decodeIfPresent(String.self, forKey: .homeCurrency) ?? d.homeCurrency
        homeTimeZone = try c.decodeIfPresent(String.self, forKey: .homeTimeZone) ?? d.homeTimeZone
        cityAliases = try c.decodeIfPresent([String: String].self, forKey: .cityAliases) ?? d.cityAliases
        webSearchURL = try c.decodeIfPresent(String.self, forKey: .webSearchURL) ?? d.webSearchURL
        rememberQuerySeconds = try c.decodeIfPresent(Double.self, forKey: .rememberQuerySeconds) ?? d.rememberQuerySeconds
    }
}

/// Reads settings.json, writing the defaults on first run so the file is easy to find.
/// `reload()` is cheap and is called each time the launcher opens, so edits apply live.
public final class SettingsStore: @unchecked Sendable {
    private let lock = NSLock()
    private var value = Settings()
    private let fileURL: URL?

    /// Pass nil for an in-memory store (tests).
    public init(fileURL: URL?) {
        self.fileURL = fileURL
        reload()
    }

    public var current: Settings {
        lock.lock(); defer { lock.unlock() }
        return value
    }

    public func reload() {
        guard let fileURL else { return }
        var loaded: Settings
        if let data = try? Data(contentsOf: fileURL), let decoded = try? JSONDecoder().decode(Settings.self, from: data) {
            loaded = decoded
        } else {
            loaded = current // keep the last good value if the file is mid-edit or invalid
            if !FileManager.default.fileExists(atPath: fileURL.path) { write(loaded, to: fileURL) }
        }
        loaded.homeCurrency = loaded.homeCurrency.uppercased()
        lock.lock(); value = loaded; lock.unlock()
    }

    private func write(_ settings: Settings, to url: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(settings) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
