import Foundation

/// Panes of System Settings as search results: type `wifi`, `sound`, `dock` or `microphone` and ↵ opens that pane.
/// The deep links are `x-apple.systempreferences:` addresses; one that macOS does not know just opens System Settings.
public struct SystemPanesProvider: SearchProvider {
    struct Pane {
        let title: String
        let link: String
        let keywords: [String]
        var symbol = "gearshape"
    }

    private static let privacy = "com.apple.preference.security?Privacy_"

    static let panes: [Pane] = [
        Pane(title: "Wi-Fi", link: "com.apple.wifi-settings-extension", keywords: ["wifi", "wireless", "internet"], symbol: "wifi"),
        Pane(title: "Bluetooth", link: "com.apple.BluetoothSettings", keywords: ["devices", "pair"], symbol: "dot.radiowaves.left.and.right"),
        Pane(title: "Network", link: "com.apple.Network-Settings.extension", keywords: ["ethernet", "vpn", "dns", "proxy"], symbol: "network"),
        Pane(title: "Sound", link: "com.apple.Sound-Settings.extension", keywords: ["audio", "volume", "speaker", "microphone", "output", "input"], symbol: "speaker.wave.2"),
        Pane(title: "Displays", link: "com.apple.Displays-Settings.extension", keywords: ["display", "monitor", "resolution", "brightness", "night shift"], symbol: "display"),
        Pane(title: "Battery", link: "com.apple.Battery-Settings.extension", keywords: ["power", "energy", "low power"], symbol: "battery.100"),
        Pane(title: "Notifications", link: "com.apple.Notifications-Settings.extension", keywords: ["alerts", "banners"], symbol: "bell"),
        Pane(title: "Focus", link: "com.apple.Focus-Settings.extension", keywords: ["do not disturb", "dnd"], symbol: "moon"),
        Pane(title: "Keyboard", link: "com.apple.Keyboard-Settings.extension", keywords: ["shortcuts", "dictation", "text replacement"], symbol: "keyboard"),
        Pane(title: "Trackpad", link: "com.apple.Trackpad-Settings.extension", keywords: ["gestures", "tap to click", "scroll"], symbol: "rectangle.and.hand.point.up.left"),
        Pane(title: "Mouse", link: "com.apple.Mouse-Settings.extension", keywords: ["scroll", "pointer"], symbol: "computermouse"),
        Pane(title: "Appearance", link: "com.apple.Appearance-Settings.extension", keywords: ["dark mode", "light mode", "accent", "theme"], symbol: "circle.lefthalf.filled"),
        Pane(title: "Wallpaper", link: "com.apple.Wallpaper-Settings.extension", keywords: ["background", "screen saver"], symbol: "photo"),
        Pane(title: "Desktop & Dock", link: "com.apple.Desktop-Settings.extension", keywords: ["dock", "stage manager", "mission control", "hot corners", "windows"], symbol: "dock.rectangle"),
        Pane(title: "Control Center", link: "com.apple.ControlCenter-Settings.extension", keywords: ["menu bar", "clock"], symbol: "switch.2"),
        Pane(title: "Lock Screen", link: "com.apple.Lock-Screen-Settings.extension", keywords: ["screen saver", "require password"], symbol: "lock.display"),
        Pane(title: "Touch ID & Password", link: "com.apple.Touch-ID-Settings.extension", keywords: ["fingerprint", "login password", "biometrics"], symbol: "touchid"),
        Pane(title: "Users & Groups", link: "com.apple.Users-Groups-Settings.extension", keywords: ["accounts", "admin"], symbol: "person.2"),
        Pane(title: "Passwords", link: "com.apple.Passwords-Settings.extension", keywords: ["keychain", "autofill"], symbol: "key"),
        Pane(title: "Internet Accounts", link: "com.apple.Internet-Accounts-Settings.extension", keywords: ["email", "calendar accounts", "icloud"], symbol: "at"),
        Pane(title: "General", link: "com.apple.systempreferences.GeneralSettings", keywords: ["about", "airdrop", "language"], symbol: "gearshape"),
        Pane(title: "About This Mac", link: "com.apple.SystemProfiler.AboutExtension", keywords: ["serial number", "model", "version", "chip", "memory"], symbol: "info.circle"),
        Pane(title: "Software Update", link: "com.apple.Software-Update-Settings.extension", keywords: ["upgrade", "macos", "updates"], symbol: "arrow.down.circle"),
        Pane(title: "Storage", link: "com.apple.settings.Storage", keywords: ["disk space", "icloud storage"], symbol: "internaldrive"),
        Pane(title: "Login Items", link: "com.apple.LoginItems-Settings.extension", keywords: ["startup", "background items", "launch at login"], symbol: "power"),
        Pane(title: "Date & Time", link: "com.apple.Date-Time-Settings.extension", keywords: ["clock", "time zone", "24 hour"], symbol: "clock"),
        Pane(title: "Language & Region", link: "com.apple.Localization-Settings.extension", keywords: ["locale", "currency", "temperature", "units", "first day of week"], symbol: "globe"),
        Pane(title: "Sharing", link: "com.apple.Sharing-Settings.extension", keywords: ["file sharing", "screen sharing", "remote login", "ssh", "hostname", "airdrop"], symbol: "square.and.arrow.up"),
        Pane(title: "Time Machine", link: "com.apple.Time-Machine-Settings.extension", keywords: ["backup", "restore"], symbol: "clock.arrow.circlepath"),
        Pane(title: "Printers & Scanners", link: "com.apple.Print-Scan-Settings.extension", keywords: ["printer", "scanner", "print"], symbol: "printer"),
        Pane(title: "Accessibility", link: "com.apple.Accessibility-Settings.extension", keywords: ["voiceover", "zoom", "reduce motion", "captions"], symbol: "accessibility"),
        Pane(title: "Siri", link: "com.apple.Siri-Settings.extension", keywords: ["assistant", "voice"], symbol: "waveform"),
        Pane(title: "Spotlight", link: "com.apple.Spotlight-Settings.extension", keywords: ["search"], symbol: "magnifyingglass"),
        Pane(title: "Screen Time", link: "com.apple.Screen-Time-Settings.extension", keywords: ["downtime", "app limits"], symbol: "hourglass"),
        Pane(title: "Privacy & Security", link: "com.apple.settings.PrivacySecurity.extension", keywords: ["security", "filevault", "firewall", "permissions"], symbol: "hand.raised"),
        Pane(title: "Privacy: Microphone", link: privacy + "Microphone", keywords: ["mic", "permission"], symbol: "mic"),
        Pane(title: "Privacy: Camera", link: privacy + "Camera", keywords: ["webcam", "permission"], symbol: "camera"),
        Pane(title: "Privacy: Accessibility", link: privacy + "Accessibility", keywords: ["permission", "control your computer"], symbol: "accessibility"),
        Pane(title: "Privacy: Screen Recording", link: privacy + "ScreenCapture", keywords: ["screen capture", "permission"], symbol: "record.circle"),
        Pane(title: "Privacy: Full Disk Access", link: privacy + "AllFiles", keywords: ["files and folders", "permission"], symbol: "externaldrive"),
        Pane(title: "Privacy: Bluetooth", link: privacy + "Bluetooth", keywords: ["permission"], symbol: "dot.radiowaves.left.and.right"),
        Pane(title: "Privacy: Location Services", link: privacy + "LocationServices", keywords: ["gps", "permission"], symbol: "location"),
    ]

    private let open: @MainActor @Sendable (URL) -> Void
    private let limit: Int

    public init(limit: Int = 4, open: @escaping @MainActor @Sendable (URL) -> Void) {
        self.limit = limit
        self.open = open
    }

    /// Word starts only, never scattered letters: panes are many and short, so loose matching would be noise.
    static func rank(_ pane: Pane, for query: String) -> Int? {
        if let tier = FuzzyMatch.tier(query: query, in: pane.title), tier >= .wordStart { return tier.rawValue * 10 }
        for keyword in pane.keywords {
            if let tier = FuzzyMatch.tier(query: query, in: keyword), tier >= .wordStart { return tier.rawValue }
        }
        return nil
    }

    public func results(for query: String) -> [SearchResult] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard q.count >= 2 else { return [] }
        let open = open
        var ranked: [(pane: Pane, score: Int)] = []
        for pane in Self.panes {
            if let score = Self.rank(pane, for: q) { ranked.append((pane, score)) }
        }
        ranked.sort { a, b in a.score != b.score ? a.score > b.score : a.pane.title < b.pane.title }
        return ranked.prefix(limit).map { entry -> SearchResult in
            let pane = entry.pane
            return SearchResult(
                    id: "pane:\(pane.link)",
                    title: pane.title,
                    subtitle: "System Settings",
                    icon: .symbol(pane.symbol),
                    primary: SearchAction("Open") {
                        if let url = URL(string: "x-apple.systempreferences:" + pane.link) { open(url) }
                    }
                )
        }
    }
}
