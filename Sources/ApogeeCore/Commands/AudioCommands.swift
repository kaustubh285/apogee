import Foundation

public struct AudioDevice: Equatable, Sendable {
    public let id: UInt32
    public let name: String
    public let symbol: String
    public let isCurrent: Bool
    public init(id: UInt32, name: String, symbol: String, isCurrent: Bool) {
        self.id = id; self.name = name; self.symbol = symbol; self.isCurrent = isCurrent
    }
}

public struct HeadphoneDevice: Equatable, Sendable {
    public let id: String
    public let name: String
    public let symbol: String
    public let isConnected: Bool
    /// As macOS reports it, e.g. "L 80% · R 75% · Case 40%" or "82%".
    public let battery: String?
    public let isBusy: Bool
    public init(id: String, name: String, symbol: String, isConnected: Bool, battery: String? = nil, isBusy: Bool = false) {
        self.id = id; self.name = name; self.symbol = symbol; self.isConnected = isConnected
        self.battery = battery; self.isBusy = isBusy
    }
}

public struct AudioState: Sendable {
    /// 0...1, or nil when the current output has no software volume.
    public var volume: Double?
    public var isMuted: Bool
    public var canToggleMute: Bool
    public var outputName: String
    public var outputs: [AudioDevice]
    public var inputs: [AudioDevice]
    public var headphones: [HeadphoneDevice]

    public init(volume: Double? = nil, isMuted: Bool = false, canToggleMute: Bool = true, outputName: String = "Output",
                outputs: [AudioDevice] = [], inputs: [AudioDevice] = [], headphones: [HeadphoneDevice] = []) {
        self.volume = volume; self.isMuted = isMuted; self.canToggleMute = canToggleMute; self.outputName = outputName
        self.outputs = outputs; self.inputs = inputs; self.headphones = headphones
    }
}

public struct AudioControls: Sendable {
    public var setVolume: @MainActor @Sendable (Double) -> Void
    public var setMuted: @MainActor @Sendable (Bool) -> Void
    public var selectOutput: @MainActor @Sendable (UInt32) -> Void
    public var selectInput: @MainActor @Sendable (UInt32) -> Void
    public var toggleHeadphone: @MainActor @Sendable (String) -> Void
    /// Bluetooth state is read from system_profiler, so it is fetched when `bt` is typed.
    /// Not main-actor: it only requests the work, which the app does off the main thread.
    public var warmHeadphones: @Sendable () -> Void

    public init(setVolume: @escaping @MainActor @Sendable (Double) -> Void = { _ in },
                setMuted: @escaping @MainActor @Sendable (Bool) -> Void = { _ in },
                selectOutput: @escaping @MainActor @Sendable (UInt32) -> Void = { _ in },
                selectInput: @escaping @MainActor @Sendable (UInt32) -> Void = { _ in },
                toggleHeadphone: @escaping @MainActor @Sendable (String) -> Void = { _ in },
                warmHeadphones: @escaping @Sendable () -> Void = {}) {
        self.setVolume = setVolume; self.setMuted = setMuted; self.selectOutput = selectOutput
        self.selectInput = selectInput; self.toggleHeadphone = toggleHeadphone; self.warmHeadphones = warmHeadphones
    }
}

/// `vol`, `vol 40`, `mute`, `out`, `in`, `bt`: the Audio tab, as typed commands.
public struct AudioCommandsProvider: SearchProvider {
    private let state: @Sendable () -> AudioState
    private let controls: AudioControls

    static let volumeWords: Set<String> = ["vol", "volume"]
    static let muteWords: Set<String> = ["mute", "unmute"]
    static let outputWords: Set<String> = ["out", "output", "speaker", "speakers"]
    static let inputWords: Set<String> = ["in", "input", "mic"]
    static let bluetoothWords: Set<String> = ["bt", "bluetooth", "headphones", "airpods"]

    public init(state: @escaping @Sendable () -> AudioState, controls: AudioControls) {
        self.state = state
        self.controls = controls
    }

    public func results(for query: String) -> [SearchResult] {
        guard let q = CommandQuery(query) else { return [] }
        if q.matches(Self.volumeWords) { return volume(q) }
        if q.matches(Self.muteWords) { return mute() }
        if q.matches(Self.outputWords) { return devices(q, outputs: true) }
        if q.matches(Self.inputWords) { return devices(q, outputs: false) }
        if q.matches(Self.bluetoothWords) { return bluetooth(q) }
        return []
    }

    // MARK: Volume and mute

    private func volume(_ q: CommandQuery) -> [SearchResult] {
        let s = state()
        guard let current = s.volume else {
            return [help("Output volume", "\(s.outputName) has no volume control", symbol: "speaker.slash")]
        }
        let typed = Int(q.rest.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces))
            .map { Double(min(max($0, 0), 100)) / 100 }
        let shown = typed ?? current
        let setVolume = controls.setVolume, setMuted = controls.setMuted
        let slider = SearchSlider(value: shown) { setVolume($0) }

        let primary: SearchAction
        if let typed {
            primary = SearchAction("Set", confirmation: "Volume \(CommandFormat.percent(typed))") { setVolume(typed) }
        } else {
            let muted = s.isMuted
            primary = SearchAction(muted ? "Unmute" : "Mute", confirmation: muted ? "Unmuted" : "Muted") { setMuted(!muted) }
        }
        return [SearchResult(
            id: "audio:volume",
            title: s.isMuted ? "Output volume (muted)" : "Output volume",
            subtitle: s.outputName,
            icon: .symbol(s.isMuted ? "speaker.slash" : "speaker.wave.2"),
            primary: primary,
            accessories: [.slider(slider), .value(CommandFormat.percent(shown))]
        )]
    }

    private func mute() -> [SearchResult] {
        let s = state()
        guard s.canToggleMute else { return [help("Can't mute \(s.outputName)", "This output has no mute control", symbol: "speaker.slash")] }
        let muted = s.isMuted
        let setMuted = controls.setMuted
        return [SearchResult(
            id: "audio:mute",
            title: muted ? "Unmute output" : "Mute output",
            subtitle: s.outputName,
            icon: .symbol(muted ? "speaker.wave.2" : "speaker.slash"),
            primary: SearchAction(muted ? "Unmute" : "Mute", confirmation: muted ? "Unmuted" : "Muted") { setMuted(!muted) }
        )]
    }

    // MARK: Output and input

    private func devices(_ q: CommandQuery, outputs: Bool) -> [SearchResult] {
        let s = state()
        let all = outputs ? s.outputs : s.inputs
        let select = outputs ? controls.selectOutput : controls.selectInput
        let kind = outputs ? "output" : "input"
        let matching = all.filter { q.rest.isEmpty || $0.name.lowercased().contains(q.rest) }
        if matching.isEmpty { return [help("No \(kind) device matches “\(q.rawRest)”", "Type \(q.word) to see them all", symbol: "speaker.slash")] }
        return matching.map { device in
            SearchResult(
                id: "audio:\(kind):\(device.id)",
                title: device.name,
                subtitle: device.isCurrent ? "Current \(kind)" : "Switch \(kind)",
                icon: .symbol(device.symbol),
                primary: SearchAction(device.isCurrent ? "" : "Switch", confirmation: "\(outputs ? "Output" : "Input"): \(device.name)") {
                    if !device.isCurrent { select(device.id) }
                },
                accessories: device.isCurrent ? [.value("✓")] : []
            )
        }
    }

    // MARK: Bluetooth

    private func bluetooth(_ q: CommandQuery) -> [SearchResult] {
        controls.warmHeadphones()
        let s = state()
        let matching = s.headphones.filter { q.rest.isEmpty || $0.name.lowercased().contains(q.rest) }
        if matching.isEmpty {
            return [help(s.headphones.isEmpty ? "No paired headphones" : "No headphones match “\(q.rawRest)”",
                         "Pair them in System Settings, Bluetooth", symbol: "headphones")]
        }
        let toggle = controls.toggleHeadphone
        return matching.map { device in
            let verb = device.isConnected ? "Disconnect" : "Connect"
            var accessories: [SearchAccessory] = []
            if let battery = device.battery, let low = Self.lowestPercent(battery) {
                accessories.append(.battery(fraction: Double(low) / 100, text: "\(low)%"))
            }
            accessories.append(.pill(device.isBusy ? "Working…" : verb, prominent: !device.isConnected && !device.isBusy))
            var status = device.isBusy ? "Working…" : (device.isConnected ? "Connected" : "Not connected")
            if let battery = device.battery, device.isConnected { status += " · \(battery)" }
            return SearchResult(
                id: "audio:bt:\(device.id)",
                title: device.name,
                subtitle: status,
                icon: .symbol(device.symbol),
                primary: SearchAction(device.isBusy ? "" : verb, confirmation: device.isConnected ? "Disconnecting \(device.name)…" : "Connecting to \(device.name)…") {
                    if !device.isBusy { toggle(device.id) }
                },
                section: "Bluetooth",
                accessories: accessories
            )
        }
    }

    /// "L 80% · R 75% · Case 40%" -> 40 (the number most worth knowing is the lowest).
    static func lowestPercent(_ text: String) -> Int? {
        let numbers = text.split(whereSeparator: { !$0.isNumber && $0 != "%" })
            .compactMap { part -> Int? in part.hasSuffix("%") ? Int(part.dropLast()) : nil }
        return numbers.min()
    }

    private func help(_ title: String, _ detail: String, symbol: String) -> SearchResult {
        SearchResult(id: "audio:help:\(title)", title: title, subtitle: detail, icon: .symbol(symbol), primary: SearchAction("") {})
    }
}
