import Foundation
import Testing
@testable import ApogeeCore

private final class Log: @unchecked Sendable {
    private let lock = NSLock(); private var items: [String] = []
    func add(_ s: String) { lock.withLock { items.append(s) } }
    var all: [String] { lock.withLock { items } }
}

// MARK: Audio

@MainActor
private func audio(_ state: AudioState = sampleAudio, log: Log = Log()) -> AudioCommandsProvider {
    AudioCommandsProvider(state: { state }, controls: AudioControls(
        setVolume: { log.add("vol:\(Int(($0 * 100).rounded()))") },
        setMuted: { log.add("muted:\($0)") },
        selectOutput: { log.add("out:\($0)") },
        selectInput: { log.add("in:\($0)") },
        toggleHeadphone: { log.add("bt:\($0)") },
        warmHeadphones: { log.add("warm") }))
}

private let sampleAudio = AudioState(
    volume: 0.62, isMuted: false, canToggleMute: true, outputName: "MacBook Speakers",
    outputs: [AudioDevice(id: 1, name: "MacBook Speakers", symbol: "laptopcomputer", isCurrent: true),
              AudioDevice(id: 2, name: "AirPods Pro", symbol: "airpodspro", isCurrent: false)],
    inputs: [AudioDevice(id: 9, name: "MacBook Microphone", symbol: "mic", isCurrent: true)],
    headphones: [HeadphoneDevice(id: "aa", name: "AirPods Pro", symbol: "airpodspro", isConnected: true, battery: "L 80% · R 75% · Case 40%"),
                 HeadphoneDevice(id: "bb", name: "WH-1000XM5", symbol: "headphones", isConnected: false)])

@MainActor
@Suite struct AudioCommandTests {
    @Test func volumeShowsSliderAtCurrentLevel() {
        let r = audio().results(for: "vol")[0]
        #expect(r.slider?.value == 0.62)
        #expect(r.subtitle == "MacBook Speakers")
        #expect(r.primary.title == "Mute")          // no number typed: ↵ toggles mute
    }

    @Test func volumeWithNumberSetsIt() {
        let log = Log()
        let r = audio(log: log).results(for: "vol 40")[0]
        #expect(r.slider?.value == 0.4)
        #expect(r.primary.title == "Set")
        r.primary.run()
        #expect(log.all == ["vol:40"])
        #expect(audio().results(for: "volume 250%")[0].slider?.value == 1)   // clamped
    }

    @Test func sliderChangeAndArrowKeys() {
        let log = Log()
        let vm = SearchViewModel(providers: [audio(log: log)])
        vm.query = "vol"
        #expect(vm.footerKeys.contains(.init("← →", "±5")))
        #expect(vm.adjust(by: 1))
        #expect(log.all == ["vol:67"])
        #expect(vm.adjust(by: -1))
        #expect(log.all == ["vol:67", "vol:57"])
    }

    @Test func arrowsAreLeftToTheFieldOnOtherRows() {
        let vm = SearchViewModel(providers: [audio()])
        vm.query = "mute"
        #expect(!vm.adjust(by: 1))
    }

    @Test func volumeUnavailableExplainsWhy() {
        var s = sampleAudio; s.volume = nil
        let r = audio(s).results(for: "vol")[0]
        #expect(r.slider == nil)
        #expect(r.subtitle == "MacBook Speakers has no volume control")
    }

    @Test func muteToggles() {
        let log = Log()
        audio(log: log).results(for: "mute")[0].primary.run()
        var muted = sampleAudio; muted.isMuted = true
        let r = audio(muted, log: log).results(for: "mute")[0]
        #expect(r.title == "Unmute output")
        r.primary.run()
        #expect(log.all == ["muted:true", "muted:false"])
    }

    @Test func outputListMarksCurrentAndSwitches() {
        let log = Log()
        let rows = audio(log: log).results(for: "out")
        #expect(rows.map(\.title) == ["MacBook Speakers", "AirPods Pro"])
        #expect(rows[0].subtitle == "Current output")
        rows[1].primary.run()
        #expect(log.all == ["out:2"])
        #expect(audio().results(for: "out air").map(\.title) == ["AirPods Pro"])
        #expect(audio().results(for: "in")[0].title == "MacBook Microphone")
    }

    @Test func bluetoothRowsShowBatteryAndVerb() {
        let log = Log()
        let rows = audio(log: log).results(for: "bt")
        #expect(log.all == ["warm"])                       // asks for fresh data as you type
        #expect(rows.map(\.title) == ["AirPods Pro", "WH-1000XM5"])
        #expect(rows[0].primary.title == "Disconnect")
        #expect(rows[1].primary.title == "Connect")
        let pills = rows.compactMap { r -> String? in
            for case .pill(let text, _) in r.accessories { return text }
            return nil
        }
        #expect(pills == ["Disconnect", "Connect"])
        var low: Int?
        for case .battery(_, let text) in rows[0].accessories { low = Int(text.dropLast()) }
        #expect(low == 40)                                 // the lowest of L, R and case
        rows[1].primary.run()
        #expect(log.all.last == "bt:bb")
    }

    @Test func otherQueriesAreIgnored() {
        #expect(audio().results(for: "safari").isEmpty)
        #expect(audio().results(for: "volcano").isEmpty)
        #expect(audio().results(for: "inkscape").isEmpty)
    }
}

// MARK: System

private let procs = [
    ProcessRef(pid: 100, startTime: 1, name: "node", cpuPercent: 35, memoryBytes: 400 * 1_048_576),
    ProcessRef(pid: 200, startTime: 2, name: "Chrome", cpuPercent: 14, memoryBytes: 2 * 1_073_741_824),
    ProcessRef(pid: 300, startTime: 3, name: "Safari", cpuPercent: 3, memoryBytes: 800 * 1_048_576),
    ProcessRef(pid: 400, startTime: 4, name: "Slack", cpuPercent: 1, memoryBytes: 500 * 1_048_576),
]
private let ports = [
    PortRef(port: 5173, pid: 100, startTime: 1, command: "node", isLocalOnly: true),
    PortRef(port: 3000, pid: 100, startTime: 1, command: "node", isLocalOnly: false),
]

@MainActor
private func system(log: Log = Log(), outcome: TerminateOutcome = .sent) -> SystemCommandsProvider {
    SystemCommandsProvider(
        state: { SystemState(cpu: 0.12, memoryUsed: 9 * 1_073_741_824, memoryTotal: 16 * 1_073_741_824, memoryPressure: 1,
                             downBytesPerSecond: 1_200_000, upBytesPerSecond: 80_000,
                             battery: BatteryState(percent: 62, isCharging: false, onAC: false, minutesRemaining: 250, health: 0.92)) },
        processes: { procs }, ports: { ports },
        controls: SystemControls(
            warm: { log.add("warm:\($0)") },
            terminate: { pid, _ in log.add("kill:\(pid)"); return outcome },
            openURL: { log.add("open:\($0.absoluteString)") },
            openActivityMonitor: { log.add("activity") }))
}

@MainActor
@Suite struct SystemCommandTests {
    @Test func overviewShowsReadoutsAndTopProcesses() {
        let rows = system().results(for: "sys")
        #expect(rows.map(\.id).prefix(4) == ["sys:cpu", "sys:memory", "sys:network", "sys:battery"])
        #expect(rows[0].subtitle == "Top: node 35%")
        #expect(rows[1].subtitle == "9.0 GB of 16.0 GB · Normal pressure")
        #expect(rows[2].subtitle == "↓ 1.2 MB/s   ↑ 80 KB/s")
        #expect(rows[3].subtitle == "4h 10m left · health 92%")
        #expect(rows.suffix(3).map(\.title) == ["node", "Chrome", "Safari"])
        #expect(rows.last?.section == "Top processes")
    }

    @Test func portsOpenInTheBrowser() {
        let log = Log()
        let rows = system(log: log).results(for: "ports")
        #expect(rows.map(\.title) == [":3000", ":5173"])        // sorted by port
        #expect(rows[0].subtitle == "node · pid 100 · all interfaces")
        #expect(rows[0].icon == .symbol("globe"))
        rows[1].primary.run()
        #expect(log.all.last == "open:http://localhost:5173")
        #expect(system().results(for: "ports 51").map(\.title) == [":5173"])
    }

    @Test func killNeedsTwoReturnsToQuit() {
        let log = Log()
        let vm = SearchViewModel(providers: [system(log: log)])
        vm.confirmationDelay = 5
        vm.query = "kill sla"
        #expect(vm.results.map(\.title) == ["Slack"])
        vm.runPrimary()
        #expect(!log.all.contains("kill:400"))                // first ↵ only arms
        #expect(vm.armedID == "sys:proc:400")
        #expect(vm.footerKeys == [.init("↵", "Press ↵ again to quit Slack"), .init("esc", "Cancel")])
        vm.runPrimary()
        #expect(log.all.contains("kill:400"))
        #expect(vm.confirmation == "Quit Slack")
    }

    @Test func armingExpiresAndResetsOnMove() async throws {
        let log = Log()
        let vm = SearchViewModel(providers: [system(log: log)])
        vm.armDuration = 0.03
        vm.query = "kill"
        vm.runPrimary()
        #expect(vm.armedID != nil)
        try await Task.sleep(for: .milliseconds(120))
        #expect(vm.armedID == nil)
        vm.runPrimary(); vm.moveDown()                        // moving to another row disarms
        #expect(vm.armedID == nil)
        vm.runPrimary()
        #expect(!log.all.contains { $0.hasPrefix("kill:") })
    }

    @Test func killReportsFailures() {
        let vm = SearchViewModel(providers: [system(outcome: .notPermitted)])
        vm.confirmationDelay = 5
        vm.query = "kill node"
        vm.runPrimary(); vm.runPrimary()
        #expect(vm.confirmation == "Not permitted (another user's process)")
    }

    @Test func portQuitIsAlsoTwoStep() {
        let log = Log()
        let vm = SearchViewModel(providers: [system(log: log)])
        vm.confirmationDelay = 5
        vm.query = "ports"
        vm.runSecondary()
        #expect(!log.all.contains { $0.hasPrefix("kill:") })
        vm.runSecondary()
        #expect(log.all.contains("kill:100"))
    }

    @Test func killFilterAndEmpty() {
        #expect(system().results(for: "kill zzz")[0].title == "No process matches “zzz”")
        #expect(system().results(for: "kill 200")[0].title == "Chrome")      // by pid
        #expect(system().results(for: "killer").isEmpty)
        #expect(system().results(for: "system settings").isEmpty)  // that is the System Settings app
    }

    @Test func asksForBackgroundData() {
        let log = Log()
        _ = system(log: log).results(for: "ports")
        _ = system(log: log).results(for: "kill")
        #expect(log.all == ["warm:ports", "warm:processes"])
    }
}

@Suite struct SettingsPanelTests {
    @Test func oldFilesKeepWorkingAndNewKeysDefault() throws {
        let old = #"{"homeCurrency":"usd","webSearchURL":"https://duckduckgo.com/?q=%s"}"#
        let s = try JSONDecoder().decode(Settings.self, from: Data(old.utf8))
        #expect(s.webSearchURL == "https://duckduckgo.com/?q=%s")
        #expect(s.disabledFeatures.isEmpty && s.showNotch && s.downloadRates && s.hotkey == "option-space")
    }

    @Test func roundTripsAndIgnoresUnknownFeatureNames() throws {
        var s = Settings()
        s.disabledFeatures = [.currency, .web]
        s.showNotch = false
        let back = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s))
        #expect(back == s)
        let odd = #"{"disabledFeatures":["math","nonsense"]}"#
        #expect(try JSONDecoder().decode(Settings.self, from: Data(odd.utf8)).disabledFeatures == [.math])
    }

    @Test func storeUpdatesAndSaves() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("apogee-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = SettingsStore(fileURL: url)
        store.update { $0.disabledFeatures.insert(.units); $0.homeCurrency = "usd" }
        let reopened = SettingsStore(fileURL: url)
        #expect(!reopened.current.isEnabled(.units))
        #expect(reopened.current.homeCurrency == "USD")
    }

    @Test func gatedProviderGoesQuietWhenOff() {
        final class Box: @unchecked Sendable { var settings = Settings() }
        let box = Box()
        let gated = GatedProvider(.units, settings: { box.settings }, UnitProvider(copy: { _ in }))
        #expect(gated.results(for: "5 km").count == 1)
        box.settings.disabledFeatures = [.units]
        #expect(gated.results(for: "5 km").isEmpty)
    }

    @Test func prefsCommandFindsTheWindow() {
        let p = SettingsCommandProvider(open: {})
        #expect(p.results(for: "prefs").first?.title == "Apogee Settings")
        #expect(p.results(for: "settings").isEmpty)      // stays System Settings'
    }
}

@Suite struct SecurityTests {
    @Test func onlyWebAddressesOpen() {
        #expect(PrivateFile.isWebURL(URL(string: "https://github.com")!))
        #expect(PrivateFile.isWebURL(URL(string: "http://localhost:3000")!))
        #expect(!PrivateFile.isWebURL(URL(string: "file:///Applications")!))
        #expect(!PrivateFile.isWebURL(URL(string: "slack://open")!))
        #expect(!PrivateFile.isWebURL(URL(string: "javascript:alert(1)")!))
    }

    @Test func handEditedLinksOutsideTheWebDoNotOpen() async {
        final class Box: @unchecked Sendable { var opened: URL? }
        let box = Box()
        let p = LinksProvider(links: { ["bad": "file:///Applications/Utilities/Terminal.app", "ok": "https://example.com"] },
                              open: { box.opened = $0 }, copy: { _ in }, editFile: {})
        await p.results(for: "bad")[0].primary.run()
        #expect(box.opened == nil)
        await p.results(for: "ok")[0].primary.run()
        #expect(box.opened?.absoluteString == "https://example.com")
    }

    @Test func webSearchSettingCannotPointAtFiles() {
        #expect(WebFallbackProvider.url(for: "cats", template: "file:///etc/passwd?%s") == nil)
        #expect(WebFallbackProvider.url(for: "cats", template: "https://duckduckgo.com/?q=%s")?.host == "duckduckgo.com")
    }

    @Test func dataFilesAreWrittenPrivate() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("apogee-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("snippets.json")
        let store = SnippetStore(fileURL: url)
        store.set("a", to: "b")
        func mode(_ u: URL) -> Int { ((try? FileManager.default.attributesOfItem(atPath: u.path))?[.posixPermissions] as? Int) ?? -1 }
        #expect(mode(url) == 0o600)
        #expect(mode(folder) == 0o700)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        // A subfolder (the default Notes folder) must stay openable: files get 0600, folders 0700.
        let sub = folder.appendingPathComponent("Notes")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: sub.path)
        PrivateFile.lockDown(folder: folder)
        #expect(mode(url) == 0o600)
        #expect(mode(sub) == 0o700)
    }
}

@Suite struct SystemPanesTests {
    private func titles(_ q: String) -> [String] {
        SystemPanesProvider(open: { _ in }).results(for: q).map(\.title)
    }

    @Test func findsPanesByNameAndKeyword() {
        #expect(titles("wifi").first == "Wi-Fi")
        #expect(titles("sound").first == "Sound")
        #expect(titles("dock").first == "Desktop & Dock")
        #expect(titles("mic").contains("Privacy: Microphone"))
        #expect(titles("dark mode").first == "Appearance")
        #expect(titles("batt").first == "Battery")
        #expect(titles("login").contains("Login Items"))
    }

    @Test func staysQuietOtherwise() {
        #expect(titles("").isEmpty)
        #expect(titles("s").isEmpty)                       // one letter is too loose
        #expect(titles("zzzz").isEmpty)
        #expect(titles("xqk").isEmpty)                     // no scattered-letter matches
        #expect(titles("so").count <= 4)
    }

    @Test func opensTheDeepLink() async {
        final class Box: @unchecked Sendable { var url: URL? }
        let box = Box()
        let p = SystemPanesProvider(open: { box.url = $0 })
        await p.results(for: "bluetooth")[0].primary.run()
        #expect(box.url?.absoluteString == "x-apple.systempreferences:com.apple.BluetoothSettings")
    }

    @Test func everyPaneIsUnique() {
        let links = SystemPanesProvider.panes.map(\.link)
        #expect(Set(links).count == links.count)
    }
}

@Suite struct HardeningTests {
    @Test func coreProcessesCannotBeQuit() {
        #expect(SystemCommandsProvider.isProtected(name: "launchd", pid: 1))
        #expect(SystemCommandsProvider.isProtected(name: "WindowServer", pid: 150))
        #expect(!SystemCommandsProvider.isProtected(name: "node", pid: 4242))
    }

    @Test func absurdRatesAreIgnored() {
        let old = RateTable(base: "USD", rates: ["GBP": 0.8, "EUR": 0.9], asOf: Date(), fetchedAt: Date())
        let bad = RateTable(base: "USD", rates: ["GBP": 8.0, "EUR": -1, "INR": 90, "JPY": .nan], asOf: Date(), fetchedAt: Date())
        let clean = bad.sanitized(against: old)
        #expect(clean?.rates["GBP"] == 0.8)       // jumped 10x: keeps the saved one
        #expect(clean?.rates["EUR"] == nil)       // negative: dropped
        #expect(clean?.rates["JPY"] == nil)       // not a number: dropped
        #expect(clean?.rates["INR"] == 90)        // new codes pass
        #expect(RateTable(base: "USD", rates: ["X": 0], asOf: Date(), fetchedAt: Date()).sanitized(against: nil) == nil)
        #expect(RateTable(base: "EUR", rates: ["GBP": 0.8], asOf: Date(), fetchedAt: Date()).sanitized(against: old) == nil)
    }
}

@Suite struct ResetTests {
    @Test func defaultsComeBackAndAreSaved() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("apogee-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = SettingsStore(fileURL: url)
        store.update { $0.showNotch = false; $0.disabledFeatures = [.web]; $0.homeCurrency = "inr" }
        store.update { $0 = Settings() }
        #expect(SettingsStore(fileURL: url).current == Settings())
    }
}
