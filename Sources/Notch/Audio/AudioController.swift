import AppKit
import AudioToolbox
import CoreAudio
import IOBluetooth

/// Volume, mute, output/input switching and paired headphones. Public APIs only:
/// Core Audio for devices and volume, IOBluetooth for connect/disconnect, and
/// `system_profiler` for headphone battery (macOS exposes AirPods left/right/case there).
///
/// Device and volume state is event-driven (Core Audio listeners, idle when nothing changes).
/// Headphones and battery are polled only while the Audio tab is visible.
@MainActor
final class AudioController: ObservableObject {
    struct Device: Identifiable, Equatable {
        let id: AudioDeviceID
        let name: String
        let symbol: String
    }

    struct Headphones: Identifiable, Equatable {
        let id: String          // Bluetooth address
        let name: String
        let symbol: String
        let isConnected: Bool
        var battery: String?    // e.g. "L 80% · R 75% · Case 40%"
    }

    @Published private(set) var outputs: [Device] = []
    @Published private(set) var inputs: [Device] = []
    @Published private(set) var defaultOutput: AudioDeviceID = 0
    @Published private(set) var defaultInput: AudioDeviceID = 0
    /// nil when the current output has no software volume (e.g. some HDMI outputs).
    @Published private(set) var volume: Float?
    @Published private(set) var isMuted = false
    @Published private(set) var canMute = false
    @Published private(set) var headphones: [Headphones] = []
    @Published private(set) var busyHeadphones: Set<String> = []

    /// Set while the user drags the slider, so listener updates don't fight the drag.
    var isEditingVolume = false

    private let system = AudioObjectID(kAudioObjectSystemObject)
    private var volumeListenerDevice: AudioDeviceID = 0
    private var volumeListeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private var pollTimer: Timer?
    private var batteryInFlight = false
    private var connectors: [String: ConnectionTarget] = [:]
    /// Mute fallback for outputs without a mute control (many Bluetooth headsets):
    /// the level to restore on unmute while "soft muted" at volume 0.
    private var softMutedVolume: Float?

    func start() {
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultInputDevice] {
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            AudioObjectAddPropertyListenerBlock(system, &address, .main) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.refreshDevices() }
            }
        }
        refreshDevices()
    }

    /// Called when the Audio tab appears or disappears.
    func setVisible(_ visible: Bool) {
        pollTimer?.invalidate()
        pollTimer = nil
        guard visible else { return }
        refreshHeadphones()
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshHeadphones() }
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    // MARK: Devices

    private func refreshDevices() {
        var outs: [Device] = []
        var ins: [Device] = []
        for id in objectList(system, kAudioHardwarePropertyDevices) {
            guard let name = string(id, kAudioObjectPropertyName) else { continue }
            let symbol = Self.symbol(forTransport: uint32(id, kAudioDevicePropertyTransportType))
            if hasStreams(id, scope: kAudioObjectPropertyScopeOutput) { outs.append(Device(id: id, name: name, symbol: symbol)) }
            if hasStreams(id, scope: kAudioObjectPropertyScopeInput) {
                ins.append(Device(id: id, name: name, symbol: symbol == "speaker.wave.2" ? "mic" : symbol))
            }
        }
        outputs = outs
        inputs = ins
        defaultOutput = deviceID(kAudioHardwarePropertyDefaultOutputDevice)
        defaultInput = deviceID(kAudioHardwarePropertyDefaultInputDevice)
        attachVolumeListeners(to: defaultOutput)
        readVolume()
    }

    func selectOutput(_ id: AudioDeviceID) { setDefault(kAudioHardwarePropertyDefaultOutputDevice, id) }
    func selectInput(_ id: AudioDeviceID) { setDefault(kAudioHardwarePropertyDefaultInputDevice, id) }

    private func setDefault(_ selector: AudioObjectPropertySelector, _ id: AudioDeviceID) {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value = id
        AudioObjectSetPropertyData(system, &address, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &value)
    }

    // MARK: Volume and mute

    private var volumeAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                   mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    private var muteAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                   mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    private func readVolume() {
        let device = defaultOutput
        var address = volumeAddress
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        if device != 0, AudioObjectHasProperty(device, &address),
           AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr {
            if !isEditingVolume { volume = value }
        } else {
            volume = nil
        }

        var mute = muteAddress
        var muted: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        canMute = device != 0 && AudioObjectHasProperty(device, &mute)
        if canMute {
            isMuted = AudioObjectGetPropertyData(device, &mute, 0, nil, &size, &muted) == noErr && muted != 0
        } else {
            // Soft mute ends if the volume is raised elsewhere (keys, Control Center).
            if let volume, volume > 0 { softMutedVolume = nil }
            isMuted = softMutedVolume != nil
        }
    }

    func setVolume(_ value: Float) {
        var address = volumeAddress
        var v = Float32(min(max(value, 0), 1))
        guard defaultOutput != 0 else { return }
        guard AudioObjectSetPropertyData(defaultOutput, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &v) == noErr else {
            readVolume() // the device refused: show what it is really at
            return
        }
        volume = v
        if v > 0 { softMutedVolume = nil }
        if isMuted, v > 0, canMute { setMuted(false) }
        if !canMute { isMuted = softMutedVolume != nil }
    }

    var canToggleMute: Bool { canMute || volume != nil }

    func setMuted(_ muted: Bool) {
        guard canMute else {
            // Fallback: volume 0, restoring the previous level on unmute.
            if muted, let current = volume, current > 0 {
                softMutedVolume = current
                setVolume(0)
                softMutedVolume = current
                isMuted = true
            } else if !muted {
                let restore = softMutedVolume ?? 0.5
                softMutedVolume = nil
                setVolume(restore)
                isMuted = false
            }
            return
        }
        var address = muteAddress
        var value: UInt32 = muted ? 1 : 0
        if AudioObjectSetPropertyData(defaultOutput, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr {
            isMuted = muted
        }
    }

    /// Follows the current output: listeners move when the default output changes.
    private func attachVolumeListeners(to device: AudioDeviceID) {
        guard device != volumeListenerDevice else { return }
        for (address, block) in volumeListeners {
            var address = address
            AudioObjectRemovePropertyListenerBlock(volumeListenerDevice, &address, .main, block)
        }
        volumeListeners.removeAll()
        volumeListenerDevice = device
        softMutedVolume = nil
        guard device != 0 else { return }
        for address in [volumeAddress, muteAddress] {
            var address = address
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                MainActor.assumeIsolated { self?.readVolume() }
            }
            if AudioObjectAddPropertyListenerBlock(device, &address, .main, block) == noErr {
                volumeListeners.append((address, block))
            }
        }
    }

    // MARK: Headphones

    func refreshHeadphones() {
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? [])
            .filter { $0.deviceClassMajor == BluetoothDeviceClassMajor(kBluetoothDeviceClassMajorAudio) }
        let previous = Dictionary(headphones.map { ($0.id, $0.battery) }, uniquingKeysWith: { first, _ in first })
        headphones = paired.compactMap { device in
            guard let address = device.addressString else { return nil }
            let id = Self.normalize(address)
            return Headphones(
                id: id,
                name: device.name ?? "Headphones",
                symbol: Self.headphoneSymbol(name: device.name ?? ""),
                isConnected: device.isConnected(),
                battery: device.isConnected() ? previous[id] ?? nil : nil
            )
        }
        .sorted { ($0.isConnected ? 0 : 1, $0.name) < ($1.isConnected ? 0 : 1, $1.name) }

        guard headphones.contains(where: \.isConnected), !batteryInFlight else { return }
        batteryInFlight = true
        Task.detached(priority: .utility) {
            let levels = BatteryLevels.read()
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.batteryInFlight = false
                self.headphones = self.headphones.map { item in
                    var item = item
                    if item.isConnected { item.battery = levels[item.id] }
                    return item
                }
            }
        }
    }

    /// Connect or disconnect a paired headphone. Connecting goes through IOBluetooth's async
    /// API (the same call `blueutil --connect` uses); macOS then routes audio to it.
    func toggleConnection(_ item: Headphones) {
        guard let device = IOBluetoothDevice(addressString: item.id.replacingOccurrences(of: ":", with: "-")),
              !busyHeadphones.contains(item.id) else { return }
        busyHeadphones.insert(item.id)
        if item.isConnected {
            device.closeConnection()
            finishConnection(item.id)
        } else {
            let target = ConnectionTarget { [weak self] in
                MainActor.assumeIsolated { self?.finishConnection(item.id) }
            }
            connectors[item.id] = target
            if device.openConnection(target) != kIOReturnSuccess {
                finishConnection(item.id)
            } else {
                // If IOBluetooth never calls back, don't leave the spinner up forever.
                DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
                    guard let self, self.connectors[item.id] === target else { return }
                    self.finishConnection(item.id)
                }
            }
        }
    }

    private func finishConnection(_ id: String) {
        connectors[id] = nil
        // Give macOS a moment to bring the audio route up before re-reading.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.busyHeadphones.remove(id)
            self?.refreshHeadphones()
        }
    }

    // MARK: Helpers

    nonisolated static func normalize(_ address: String) -> String {
        address.uppercased().replacingOccurrences(of: "-", with: ":")
    }

    private static func headphoneSymbol(name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("airpods max") { return "airpodsmax" }
        if lower.contains("airpods pro") { return "airpodspro" }
        if lower.contains("airpods") { return "airpods" }
        return "headphones"
    }

    static func symbol(forTransport transport: UInt32) -> String {
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: "headphones"
        case kAudioDeviceTransportTypeAirPlay: "airplayaudio"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: "tv"
        case kAudioDeviceTransportTypeUSB: "cable.connector"
        case kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate: "waveform"
        default: "speaker.wave.2"
        }
    }

    private func objectList(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private func hasStreams(_ device: AudioObjectID, scope: AudioObjectPropertyScope) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr && size > 0
    }

    private func deviceID(_ selector: AudioObjectPropertySelector) -> AudioDeviceID {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(system, &address, 0, nil, &size, &id)
        return id
    }

    private func uint32(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32 {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value)
        return value
    }

    private func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, UnsafeMutableRawPointer($0))
        }
        guard status == noErr, let cf = value?.takeRetainedValue() else { return nil }
        return cf as String
    }
}

/// Receives IOBluetooth's async `connectionComplete` callback.
private final class ConnectionTarget: NSObject {
    private let done: () -> Void
    init(done: @escaping () -> Void) { self.done = done }

    @objc func connectionComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        done()
    }
}

/// Headphone battery as macOS reports it in `system_profiler` (AirPods: left/right/case;
/// other headsets: a single level when they report one). Keyed by normalized address.
enum BatteryLevels {
    static func read() -> [String: String] {
        guard let out = Shell.run("/usr/sbin/system_profiler", ["-json", "SPBluetoothDataType"], timeout: 5),
              let data = out.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]],
              let connected = sections.first?["device_connected"] as? [[String: Any]] else { return [:] }

        var result: [String: String] = [:]
        for entry in connected {
            for (_, value) in entry {
                guard let props = value as? [String: Any],
                      let address = props["device_address"] as? String else { continue }
                var parts: [String] = []
                if let left = props["device_batteryLevelLeft"] as? String { parts.append("L \(left)") }
                if let right = props["device_batteryLevelRight"] as? String { parts.append("R \(right)") }
                if let main = props["device_batteryLevelMain"] as? String { parts.append(main) }
                if let box = props["device_batteryLevelCase"] as? String { parts.append("Case \(box)") }
                if !parts.isEmpty { result[AudioController.normalize(address)] = parts.joined(separator: " · ") }
            }
        }
        return result
    }
}
