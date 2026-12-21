import Foundation

/// CPU, memory, network and battery readouts for the hover glance and the `sys` command.
///
/// Nothing runs while neither is on screen: sampling starts when the first of them asks for it
/// (`retain`) and stops when the last lets go (`release`). Readers are recreated on each start,
/// so the first rate is measured over a fresh window, not the time since the last use.
@MainActor
final class SystemMonitor: ObservableObject {
    @Published private(set) var cpu: Double = 0
    @Published private(set) var memory: MemorySample?
    @Published private(set) var network = NetworkRate(downBytesPerSec: 0, upBytesPerSec: 0)
    @Published private(set) var battery: BatteryInfo?
    /// False until the first CPU and network rates have been measured (they need two samples).
    @Published private(set) var hasRates = false

    private var cpuReader = CPUReader()
    private var networkReader = NetworkReader()
    private var timer: Timer?
    private var demand = 0

    /// Something started showing live readouts.
    func retain() {
        demand += 1
        guard timer == nil else { return }
        cpuReader = CPUReader()
        networkReader = NetworkReader()
        hasRates = false
        sample()
        refreshBattery()
        let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        // Lets macOS coalesce wake-ups with other timers (saves energy).
        t.tolerance = 0.4
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// That something went away. The timer stops when nothing needs it.
    func release() {
        demand = max(0, demand - 1)
        guard demand == 0 else { return }
        timer?.invalidate()
        timer = nil
    }

    /// One cheap read, e.g. when the battery line is about to be shown.
    func refreshBattery() { battery = BatteryReader.read() }

    private func sample() {
        if let value = cpuReader.read() { cpu = value; hasRates = true }
        if let sample = MemoryReader.read() { memory = sample }
        if let rate = networkReader.read() { network = rate }
    }
}


extension SystemMonitor {
    /// "12%", or "–" until the first two samples exist.
    var cpuText: String { hasRates ? "\(Int((cpu * 100).rounded()))%" : "–" }

    /// "8.1 GB", or "–" before the first sample.
    var memoryText: String {
        guard let used = memory?.used else { return "–" }
        return String(format: "%.1f GB", Double(used) / 1_073_741_824)
    }
}
