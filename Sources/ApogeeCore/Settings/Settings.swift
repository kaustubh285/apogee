import Foundation

/// Things in the launcher that can be switched off in Settings.
public enum Feature: String, CaseIterable, Codable, Sendable {
    case apps, claude, snippets, quicklinks, notes, audio, system, systemPanes, math, units, dates, currency, time, web

    public var title: String {
        switch self {
        case .apps: "Apps"
        case .claude: "Claude Code sessions"
        case .snippets: "Snippets"
        case .quicklinks: "Quicklinks"
        case .notes: "Notes"
        case .audio: "Audio and Bluetooth"
        case .system: "System info and ports"
        case .systemPanes: "System Settings panes"
        case .math: "Calculator"
        case .units: "Unit conversion"
        case .dates: "Date math"
        case .currency: "Currency"
        case .time: "Time zones"
        case .web: "Web search"
        }
    }

    public var detail: String {
        switch self {
        case .apps: "Find and open apps"
        case .claude: "Sessions that need you, in the launcher and the notch"
        case .snippets: "snip, and your saved text triggers"
        case .quicklinks: "link, and your saved web addresses"
        case .notes: "n <text> saves a note, any words find one"
        case .audio: "vol, mute, out, in, bt"
        case .system: "sys, cpu, ports, kill"
        case .systemPanes: "wifi, sound, dock, privacy, microphone"
        case .math: "12*(3+4), 20% of 150"
        case .units: "5 km in miles, 72 f to c"
        case .dates: "dec 25, in 3 weeks"
        case .currency: "100 usd to eur"
        case .time: "time tokyo"
        case .web: "Search the web when nothing else matches"
        }
    }
}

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

    /// Launcher sources switched off in Settings (raw `Feature` names).
    public var disabledFeatures: Set<Feature> = []
    /// The global shortcut: one of `HotkeyChoice`'s ids, such as "option-space".
    public var hotkey = "option-space"
    /// The date and battery in the empty field, and CPU and memory in the footer.
    public var showFieldStats = true
    public var showFooterStats = true
    /// The ambient notch at the top of the screen, and its hover glance.
    public var showNotch = true
    public var glanceOnHover = true
    /// Watching for the microphone and camera being in use (notch dots, menu bar icon, footer).
    public var micCameraIndicators = true
    /// Where notes live. Empty means Apogee's own `Notes` folder; any folder of `.md` and `.txt` files works.
    public var notesFolder = ""
    /// The once-a-day exchange rate download. Off: only cached rates are used.
    public var downloadRates = true
    /// Near-live quotes for GBP, INR, CAD and USD (from Yahoo Finance), fetched only when you convert between them.
    public var liveRates = true
    /// Caps Lock becomes Hyper (⌘⌃⌥⇧ held together). Off by default: it needs Accessibility permission.
    public var hyperKey = false
    /// Hyper includes Shift. Off: the three-modifier "Super" (⌘⌃⌥).
    public var hyperIncludesShift = true
    /// A quick tap of the Hyper key on its own.
    public var hyperTap = HyperTapAction.capsLock

    public init() {}

    public func isEnabled(_ feature: Feature) -> Bool { !disabledFeatures.contains(feature) }

    private enum CodingKeys: String, CodingKey {
        case homeCurrency, homeTimeZone, cityAliases, webSearchURL, rememberQuerySeconds
        case disabledFeatures, hotkey, showFieldStats, showFooterStats, showNotch, glanceOnHover, micCameraIndicators, downloadRates, liveRates, notesFolder, hyperKey, hyperIncludesShift, hyperTap
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings()
        homeCurrency = try c.decodeIfPresent(String.self, forKey: .homeCurrency) ?? d.homeCurrency
        homeTimeZone = try c.decodeIfPresent(String.self, forKey: .homeTimeZone) ?? d.homeTimeZone
        cityAliases = try c.decodeIfPresent([String: String].self, forKey: .cityAliases) ?? d.cityAliases
        webSearchURL = try c.decodeIfPresent(String.self, forKey: .webSearchURL) ?? d.webSearchURL
        rememberQuerySeconds = try c.decodeIfPresent(Double.self, forKey: .rememberQuerySeconds) ?? d.rememberQuerySeconds
        // Unknown names (a typo, or a feature from a newer version) are ignored rather than failing the whole file.
        let names = try c.decodeIfPresent([String].self, forKey: .disabledFeatures) ?? []
        disabledFeatures = Set(names.compactMap(Feature.init(rawValue:)))
        hotkey = try c.decodeIfPresent(String.self, forKey: .hotkey) ?? d.hotkey
        showFieldStats = try c.decodeIfPresent(Bool.self, forKey: .showFieldStats) ?? d.showFieldStats
        showFooterStats = try c.decodeIfPresent(Bool.self, forKey: .showFooterStats) ?? d.showFooterStats
        showNotch = try c.decodeIfPresent(Bool.self, forKey: .showNotch) ?? d.showNotch
        glanceOnHover = try c.decodeIfPresent(Bool.self, forKey: .glanceOnHover) ?? d.glanceOnHover
        micCameraIndicators = try c.decodeIfPresent(Bool.self, forKey: .micCameraIndicators) ?? d.micCameraIndicators
        downloadRates = try c.decodeIfPresent(Bool.self, forKey: .downloadRates) ?? d.downloadRates
        liveRates = try c.decodeIfPresent(Bool.self, forKey: .liveRates) ?? d.liveRates
        hyperKey = try c.decodeIfPresent(Bool.self, forKey: .hyperKey) ?? d.hyperKey
        hyperIncludesShift = try c.decodeIfPresent(Bool.self, forKey: .hyperIncludesShift) ?? d.hyperIncludesShift
        hyperTap = (try? c.decodeIfPresent(String.self, forKey: .hyperTap)).flatMap { $0 }.flatMap(HyperTapAction.init(rawValue:)) ?? d.hyperTap
        notesFolder = try c.decodeIfPresent(String.self, forKey: .notesFolder) ?? d.notesFolder
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(homeCurrency, forKey: .homeCurrency)
        try c.encode(homeTimeZone, forKey: .homeTimeZone)
        try c.encode(cityAliases, forKey: .cityAliases)
        try c.encode(webSearchURL, forKey: .webSearchURL)
        try c.encode(rememberQuerySeconds, forKey: .rememberQuerySeconds)
        try c.encode(disabledFeatures.map(\.rawValue).sorted(), forKey: .disabledFeatures)
        try c.encode(hotkey, forKey: .hotkey)
        try c.encode(showFieldStats, forKey: .showFieldStats)
        try c.encode(showFooterStats, forKey: .showFooterStats)
        try c.encode(showNotch, forKey: .showNotch)
        try c.encode(glanceOnHover, forKey: .glanceOnHover)
        try c.encode(micCameraIndicators, forKey: .micCameraIndicators)
        try c.encode(downloadRates, forKey: .downloadRates)
        try c.encode(liveRates, forKey: .liveRates)
        try c.encode(hyperKey, forKey: .hyperKey)
        try c.encode(hyperIncludesShift, forKey: .hyperIncludesShift)
        try c.encode(hyperTap.rawValue, forKey: .hyperTap)
        try c.encode(notesFolder, forKey: .notesFolder)
    }
}

/// Reads settings.json, writing the defaults on first run so the file is easy to find.
/// `reload()` is cheap and is called each time the launcher opens, so edits apply live.
/// `update` is what the Settings window uses: change, save, done.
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

    /// Applies a change and saves it. Reads the file first so a hand edit since the last reload is kept.
    @discardableResult
    public func update(_ change: (inout Settings) -> Void) -> Settings {
        reload()
        lock.lock()
        change(&value)
        value.homeCurrency = value.homeCurrency.uppercased()
        let updated = value
        lock.unlock()
        if let fileURL { write(updated, to: fileURL) }
        return updated
    }

    public var url: URL? { fileURL }

    private func write(_ settings: Settings, to url: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(settings) else { return }
        PrivateFile.write(data, to: url)
    }
}

/// Wraps a provider so Settings can switch it off. Disabled, it returns nothing and the others carry on.
public struct GatedProvider: SearchProvider {
    private let feature: Feature
    private let settings: @Sendable () -> Settings
    private let inner: any SearchProvider

    public init(_ feature: Feature, settings: @escaping @Sendable () -> Settings, _ inner: any SearchProvider) {
        self.feature = feature
        self.settings = settings
        self.inner = inner
    }

    public func results(for query: String) -> [SearchResult] {
        settings().isEnabled(feature) ? inner.results(for: query) : []
    }
}

/// `prefs`, `preferences` or `apogee` opens the Settings window. (`settings` is left to System Settings.)
public struct SettingsCommandProvider: SearchProvider {
    private let open: @MainActor @Sendable () -> Void

    public init(open: @escaping @MainActor @Sendable () -> Void) { self.open = open }

    public func results(for query: String) -> [SearchResult] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard ["prefs", "preferences", "apogee", "apogee settings", "apogee prefs"].contains(q) else { return [] }
        let open = open
        return [SearchResult(
            id: "apogee:settings",
            title: "Apogee Settings",
            subtitle: "Turn features on and off, pick the shortcut and your home currency",
            icon: .symbol("gearshape"),
            primary: SearchAction("Open") { open() }
        )]
    }
}
