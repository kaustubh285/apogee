import Foundation

/// Schedules the system readers with two tiers, to keep the app's own footprint near zero:
/// - Base tier (always on, every 2 s): CPU, memory, network. A few syscalls each,
///   so the sparklines already have history when the tab is opened.
/// - Detail tier (only while the System tab is visible): processes (`ps`), ports (`lsof`),
///   Wi-Fi, Bluetooth, audio output, battery.
@MainActor
final class SystemMonitor: ObservableObject {
    nonisolated static let historyLength = 60

    @Published private(set) var cpu: Double = 0
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var memory: MemorySample?
    @Published private(set) var memoryHistory: [Double] = []
    @Published private(set) var network = NetworkRate(downBytesPerSec: 0, upBytesPerSec: 0)
    @Published private(set) var downHistory: [Double] = []
    @Published private(set) var upHistory: [Double] = []

    @Published private(set) var battery: BatteryInfo?
    @Published private(set) var topProcesses: [ProcessRow] = []
    @Published private(set) var ports: [ListeningPort] = []
    @Published private(set) var wifi: WiFiInfo?
    @Published private(set) var bluetoothOn = false
    @Published private(set) var bluetoothDevices: [BluetoothDeviceInfo] = []
    @Published private(set) var audioOutput: AudioOutputInfo?

    private let cpuReader = CPUReader()
    private let networkReader = NetworkReader()
    private var baseTimer: Timer?
    private var detailTimer: Timer?
    private var detailInFlight = false
    private var detailActive = false

    func start() {
        guard baseTimer == nil else { return }
        sampleBase()
        baseTimer = makeTimer(interval: 2) { $0.sampleBase() }
    }

    /// One cheap read for the hover glance, which has no detail tier running.
    func refreshBattery() { battery = BatteryReader.read() }

    /// Called when the System tab appears or disappears.
    func setDetailActive(_ active: Bool) {
        guard active != detailActive else { return }
        detailActive = active
        detailTimer?.invalidate()
        detailTimer = nil
        guard active else { return }
        sampleDetail()
        detailTimer = makeTimer(interval: 3) { $0.sampleDetail() }
    }

    /// Re-read processes and ports right away, e.g. after a kill.
    func refreshDetailSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.sampleDetail() }
    }

    // MARK: Sampling

    private func sampleBase() {
        if let value = cpuReader.read() {
            cpu = value
            append(value, to: &cpuHistory)
        }
        if let sample = MemoryReader.read() {
            memory = sample
            append(sample.fraction, to: &memoryHistory)
        }
        if let rate = networkReader.read() {
            network = rate
            append(rate.downBytesPerSec, to: &downHistory)
            append(rate.upBytesPerSec, to: &upHistory)
        }
    }

    private func sampleDetail() {
        // These are cheap framework calls; do them on main.
        battery = BatteryReader.read()
        wifi = WiFiReader.read()
        audioOutput = AudioOutputReader.read()
        bluetoothOn = BluetoothReader.isPoweredOn
        bluetoothDevices = bluetoothOn ? BluetoothReader.connectedDevices() : []

        // Subprocesses go to a background queue; skip if the last run hasn't finished.
        guard !detailInFlight else { return }
        detailInFlight = true
        Task.detached(priority: .utility) {
            let processes = ProcessReaders.topProcesses()
            let ports = ProcessReaders.listeningPorts()
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.detailInFlight = false
                if self.topProcesses != processes { self.topProcesses = processes }
                if self.ports != ports { self.ports = ports }
            }
        }
    }

    private func append(_ value: Double, to history: inout [Double]) {
        history.append(value)
        if history.count > Self.historyLength { history.removeFirst(history.count - Self.historyLength) }
    }

    private func makeTimer(interval: TimeInterval, _ tick: @escaping @MainActor (SystemMonitor) -> Void) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                tick(self)
            }
        }
        // Tolerance lets macOS coalesce wake-ups with other timers (saves energy).
        timer.tolerance = interval * 0.25
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }
}
