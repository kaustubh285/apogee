import AppKit
import CoreAudio
import NotchCore

/// Connects the launcher's typed commands (pure providers in NotchCore) to the controllers that
/// already do the work. The providers only see small value types and closures.
@MainActor
enum CommandAdapters {
    // MARK: Audio

    static func audioProvider(_ audio: AudioController) -> AudioCommandsProvider {
        var lastWarm = Date.distantPast
        return AudioCommandsProvider(
            state: { MainActor.assumeIsolated { audioState(audio) } },
            controls: AudioControls(
                setVolume: { audio.setVolume(Float($0)) },
                setMuted: { audio.setMuted($0) },
                selectOutput: { audio.selectOutput($0) },
                selectInput: { audio.selectInput($0) },
                toggleHeadphone: { id in
                    if let item = audio.headphones.first(where: { $0.id == id }) { audio.toggleConnection(item) }
                },
                // Headphones come from system_profiler, so refresh at most every 15 s while `bt` is typed.
                warmHeadphones: {
                    DispatchQueue.main.async {
                        guard Date().timeIntervalSince(lastWarm) > 15 else { return }
                        lastWarm = Date()
                        audio.refreshHeadphones()
                    }
                }
            )
        )
    }

    private static func audioState(_ audio: AudioController) -> AudioState {
        func map(_ devices: [AudioController.Device], current: AudioDeviceID) -> [AudioDevice] {
            devices.map { AudioDevice(id: $0.id, name: $0.name, symbol: $0.symbol, isCurrent: $0.id == current) }
        }
        return AudioState(
            volume: audio.volume.map(Double.init),
            isMuted: audio.isMuted,
            canToggleMute: audio.canToggleMute,
            outputName: audio.outputs.first { $0.id == audio.defaultOutput }?.name ?? "Output",
            outputs: map(audio.outputs, current: audio.defaultOutput),
            inputs: map(audio.inputs, current: audio.defaultInput),
            headphones: audio.headphones.map {
                HeadphoneDevice(id: $0.id, name: $0.name, symbol: $0.symbol, isConnected: $0.isConnected,
                                battery: $0.battery, isBusy: audio.busyHeadphones.contains($0.id))
            }
        )
    }

    // MARK: Notes

    static func noteProvider(_ store: NoteStore) -> NoteCommandsProvider {
        NoteCommandsProvider(
            text: { MainActor.assumeIsolated { store.text } },
            append: { store.append($0) },
            open: {
                store.saveNow()
                if !FileManager.default.fileExists(atPath: store.fileURL.path) {
                    try? "".write(to: store.fileURL, atomically: true, encoding: .utf8)
                }
                // The default plain-text editor, not whatever claims .md.
                if let editor = NSWorkspace.shared.urlForApplication(toOpen: .plainText) {
                    NSWorkspace.shared.open([store.fileURL], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
                } else {
                    NSWorkspace.shared.open(store.fileURL)
                }
            }
        )
    }
}

/// Process and port lists for `kill`, `ports` and `sys`. They come from `ps` and `lsof`, so they are
/// loaded in the background when one of those commands is typed, then the open panel refreshes.
@MainActor
final class SystemSnapshot {
    private(set) var processes: [ProcessRef] = []
    private(set) var ports: [PortRef] = []
    var onChange: (() -> Void)?

    private let monitor: SystemMonitor
    private var lastProcesses = Date.distantPast
    private var lastPorts = Date.distantPast
    private var processesInFlight = false
    private var portsInFlight = false

    init(monitor: SystemMonitor) { self.monitor = monitor }

    func state() -> SystemState {
        let b = monitor.battery
        return SystemState(
            cpu: monitor.cpu,
            memoryUsed: monitor.memory?.used ?? 0,
            memoryTotal: monitor.memory?.total ?? 0,
            memoryPressure: Int(monitor.memory?.pressureLevel ?? 1),
            downBytesPerSecond: monitor.network.downBytesPerSec,
            upBytesPerSecond: monitor.network.upBytesPerSec,
            battery: b.map { BatteryState(percent: $0.percent, isCharging: $0.isCharging, onAC: $0.onAC,
                                          minutesRemaining: $0.minutesRemaining, health: $0.health) }
        )
    }

    func warm(_ need: SystemNeed) {
        switch need {
        case .processes: loadProcesses()
        case .ports: loadPorts()
        }
    }

    private func loadProcesses() {
        monitor.refreshBattery()
        guard !processesInFlight, Date().timeIntervalSince(lastProcesses) > 2 else { return }
        processesInFlight = true
        lastProcesses = Date()
        Task.detached(priority: .userInitiated) {
            let rows = ProcessReaders.topProcesses(limit: 400)
            let refs = rows.map { ProcessRef(pid: $0.pid, startTime: $0.identity?.startTime, name: $0.name,
                                             cpuPercent: $0.cpuPercent, memoryBytes: $0.memoryBytes) }
            await MainActor.run { [weak self] in
                self?.processesInFlight = false
                self?.processes = refs
                self?.onChange?()
            }
        }
    }

    private func loadPorts() {
        guard !portsInFlight, Date().timeIntervalSince(lastPorts) > 2 else { return }
        portsInFlight = true
        lastPorts = Date()
        Task.detached(priority: .userInitiated) {
            let rows = ProcessReaders.listeningPorts()
            let refs = rows.map { PortRef(port: $0.port, pid: $0.pid, startTime: $0.identity?.startTime,
                                          command: $0.command, isLocalOnly: $0.isLocalOnly) }
            await MainActor.run { [weak self] in
                self?.portsInFlight = false
                self?.ports = refs
                self?.onChange?()
            }
        }
    }

    func terminate(pid: Int32, startTime: UInt64?) -> TerminateOutcome {
        // The start time was captured when the process was listed, so a reused PID is never hit.
        guard let start = startTime ?? ProcessReaders.identity(of: pid)?.startTime else { return .exited }
        switch ProcessReaders.terminate(ProcessIdentity(pid: pid, startTime: start)) {
        case .sent: return .sent
        case .notPermitted: return .notPermitted
        case .exited: return .exited
        case .failed: return .failed
        }
    }

    func provider() -> SystemCommandsProvider {
        SystemCommandsProvider(
            state: { MainActor.assumeIsolated { self.state() } },
            processes: { MainActor.assumeIsolated { self.processes } },
            ports: { MainActor.assumeIsolated { self.ports } },
            controls: SystemControls(
                warm: { need in DispatchQueue.main.async { self.warm(need) } },
                terminate: { pid, start in self.terminate(pid: pid, startTime: start) },
                openURL: { NSWorkspace.shared.open($0) },
                openActivityMonitor: {
                    let url = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
                    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                }
            )
        )
    }
}
