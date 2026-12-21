import Darwin
import Foundation
import IOKit
import IOKit.ps

// Cheap, root-free system readers. Approaches follow exelban/stats (MIT):
// CPU via host_statistics, memory via host_statistics64, network via sysctl
// NET_RT_IFLIST2, battery via IOPowerSources and the AppleSmartBattery registry entry.

/// The host port, fetched once. Every mach_host_self() call adds a send-right reference
/// that is never released, so calling it per sample would leak until the count overflows.
private let hostPort: mach_port_t = mach_host_self()

// MARK: CPU

final class CPUReader {
    private var previous: host_cpu_load_info?

    /// Total CPU usage 0...1 since the previous call. Returns nil on the first call.
    func read() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(hostPort, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        defer { previous = info }
        guard let prev = previous else { return nil }

        // cpu_ticks: (user, system, idle, nice)
        let user = Double(info.cpu_ticks.0 &- prev.cpu_ticks.0)
        let system = Double(info.cpu_ticks.1 &- prev.cpu_ticks.1)
        let idle = Double(info.cpu_ticks.2 &- prev.cpu_ticks.2)
        let nice = Double(info.cpu_ticks.3 &- prev.cpu_ticks.3)
        let total = user + system + idle + nice
        guard total > 0 else { return nil }
        return (user + system + nice) / total
    }
}

// MARK: Memory

struct MemorySample {
    let used: UInt64
    let total: UInt64
    /// 1 normal, 2 warning, 4 critical (kern.memorystatus_vm_pressure_level).
    let pressureLevel: Int32

    var fraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
}

enum MemoryReader {
    static func read() -> MemorySample? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(hostPort, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let page = UInt64(vm_kernel_page_size)
        // Matches Activity Monitor's "Memory Used": app memory + wired + compressed.
        let app = UInt64(stats.internal_page_count) &- UInt64(stats.purgeable_count)
        let used = (app + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * page

        var level: Int32 = 1
        var size = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0)

        return MemorySample(used: used, total: ProcessInfo.processInfo.physicalMemory, pressureLevel: level)
    }
}

// MARK: Network

struct NetworkRate {
    let downBytesPerSec: Double
    let upBytesPerSec: Double
}

final class NetworkReader {
    private var previous: (inBytes: UInt64, outBytes: UInt64, time: TimeInterval)?

    /// Throughput across physical interfaces (en*) since the previous call.
    /// Virtual interfaces (utun for Tailscale/VPN, bridges) are skipped to avoid double counting.
    func read() -> NetworkRate? {
        guard let totals = Self.totals() else { return nil }
        let now = ProcessInfo.processInfo.systemUptime
        defer { previous = (totals.0, totals.1, now) }
        guard let prev = previous else { return nil }
        let dt = now - prev.time
        guard dt > 0 else { return nil }
        let down = Double(totals.0 &- prev.inBytes) / dt
        let up = Double(totals.1 &- prev.outBytes) / dt
        // A counter reset (interface going down) would wrap to a huge number: drop that sample.
        guard down < 1e11, up < 1e11 else { return nil }
        return NetworkRate(downBytesPerSec: down, upBytesPerSec: up)
    }

    private static func totals() -> (UInt64, UInt64)? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return nil }

        var inBytes: UInt64 = 0
        var outBytes: UInt64 = 0
        var nameBuffer = [CChar](repeating: 0, count: Int(IF_NAMESIZE))

        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                defer { offset += Int(header.ifm_msglen) }
                guard header.ifm_msglen > 0 else { offset = length; return }
                guard Int32(header.ifm_type) == RTM_IFINFO2 else { continue }
                // Only read the larger if_msghdr2 when the whole record is inside the buffer.
                let fullSize = MemoryLayout<if_msghdr2>.size
                guard Int(header.ifm_msglen) >= fullSize, offset + fullSize <= length else { continue }

                let msg = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                guard msg.ifm_flags & IFF_LOOPBACK == 0,
                      let cName = if_indextoname(UInt32(msg.ifm_index), &nameBuffer),
                      String(cString: cName).hasPrefix("en") else { continue }
                inBytes &+= msg.ifm_data.ifi_ibytes
                outBytes &+= msg.ifm_data.ifi_obytes
            }
        }
        return (inBytes, outBytes)
    }
}

// MARK: Battery

struct BatteryInfo {
    let percent: Int
    let isCharging: Bool
    let onAC: Bool
    let isCharged: Bool
    /// Minutes, nil while macOS is still calculating.
    let minutesRemaining: Int?
    let cycleCount: Int?
    /// Max capacity vs design capacity, 0...1.
    let health: Double?
}

enum BatteryReader {
    static func read() -> BatteryInfo? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }

        for source in sources {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  (desc["Type"] as? String) == "InternalBattery",
                  let current = desc["Current Capacity"] as? Int,
                  let max = desc["Max Capacity"] as? Int, max > 0 else { continue }

            let charging = desc["Is Charging"] as? Bool ?? false
            let onAC = (desc["Power Source State"] as? String) == "AC Power"
            let minutesKey = charging ? "Time to Full Charge" : "Time to Empty"
            let minutes = (desc[minutesKey] as? Int).flatMap { $0 > 0 ? $0 : nil }
            let registry = smartBatteryProperties()

            return BatteryInfo(
                percent: Int((Double(current) / Double(max) * 100).rounded()),
                isCharging: charging,
                onAC: onAC,
                isCharged: desc["Is Charged"] as? Bool ?? false,
                minutesRemaining: (onAC && !charging) ? nil : minutes,
                cycleCount: registry.cycles,
                health: registry.health
            )
        }
        return nil
    }

    private static func smartBatteryProperties() -> (cycles: Int?, health: Double?) {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return (nil, nil) }
        defer { IOObjectRelease(service) }

        func int(_ key: String) -> Int? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Int
        }
        let cycles = int("CycleCount")
        var health: Double?
        if let raw = int("AppleRawMaxCapacity"), let design = int("DesignCapacity"), design > 0 {
            health = min(Double(raw) / Double(design), 1)
        }
        return (cycles, health)
    }
}
