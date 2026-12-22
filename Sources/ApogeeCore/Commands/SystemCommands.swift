import Foundation

public struct ProcessRef: Equatable, Sendable {
    public let pid: Int32
    public let startTime: UInt64?
    public let name: String
    public let cpuPercent: Double
    public let memoryBytes: UInt64
    public init(pid: Int32, startTime: UInt64?, name: String, cpuPercent: Double, memoryBytes: UInt64) {
        self.pid = pid; self.startTime = startTime; self.name = name; self.cpuPercent = cpuPercent; self.memoryBytes = memoryBytes
    }
}

public struct PortRef: Equatable, Sendable {
    public let port: Int
    public let pid: Int32
    public let startTime: UInt64?
    public let command: String
    public let isLocalOnly: Bool
    public init(port: Int, pid: Int32, startTime: UInt64?, command: String, isLocalOnly: Bool) {
        self.port = port; self.pid = pid; self.startTime = startTime; self.command = command; self.isLocalOnly = isLocalOnly
    }
}

public struct BatteryState: Equatable, Sendable {
    public let percent: Int
    public let isCharging: Bool
    public let onAC: Bool
    public let minutesRemaining: Int?
    public let health: Double?
    public init(percent: Int, isCharging: Bool, onAC: Bool, minutesRemaining: Int? = nil, health: Double? = nil) {
        self.percent = percent; self.isCharging = isCharging; self.onAC = onAC
        self.minutesRemaining = minutesRemaining; self.health = health
    }
}

public struct SystemState: Sendable {
    public var cpu: Double               // 0...1
    public var memoryUsed: UInt64
    public var memoryTotal: UInt64
    public var memoryPressure: Int       // 1 normal, 2 warning, 4 critical
    public var downBytesPerSecond: Double
    public var upBytesPerSecond: Double
    public var battery: BatteryState?

    public init(cpu: Double = 0, memoryUsed: UInt64 = 0, memoryTotal: UInt64 = 0, memoryPressure: Int = 1,
                downBytesPerSecond: Double = 0, upBytesPerSecond: Double = 0, battery: BatteryState? = nil) {
        self.cpu = cpu; self.memoryUsed = memoryUsed; self.memoryTotal = memoryTotal; self.memoryPressure = memoryPressure
        self.downBytesPerSecond = downBytesPerSecond; self.upBytesPerSecond = upBytesPerSecond; self.battery = battery
    }
}

public enum TerminateOutcome: Sendable { case sent, notPermitted, exited, failed }

/// What the commands need loaded in the background before they can answer.
public enum SystemNeed: Sendable { case processes, ports }

public struct SystemControls: Sendable {
    /// Called as the command is typed, so `ps` and `lsof` run off the main thread and the
    /// list fills in a moment later.
    public var warm: @Sendable (SystemNeed) -> Void
    public var terminate: @MainActor @Sendable (_ pid: Int32, _ startTime: UInt64?) -> TerminateOutcome
    public var openURL: @MainActor @Sendable (URL) -> Void
    public var openActivityMonitor: @MainActor @Sendable () -> Void

    public init(warm: @escaping @Sendable (SystemNeed) -> Void = { _ in },
                terminate: @escaping @MainActor @Sendable (Int32, UInt64?) -> TerminateOutcome = { _, _ in .failed },
                openURL: @escaping @MainActor @Sendable (URL) -> Void = { _ in },
                openActivityMonitor: @escaping @MainActor @Sendable () -> Void = {}) {
        self.warm = warm; self.terminate = terminate; self.openURL = openURL; self.openActivityMonitor = openActivityMonitor
    }
}

/// `sys`, `ports`, `kill <process>`: the System tab, as typed commands. Quitting a process is
/// two-step (↵ arms, ↵ again sends SIGTERM), as the tab's two-click confirm was.
public struct SystemCommandsProvider: SearchProvider {
    private let state: @Sendable () -> SystemState
    private let processes: @Sendable () -> [ProcessRef]
    private let ports: @Sendable () -> [PortRef]
    private let controls: SystemControls
    private let listLimit: Int

    // Only words nobody types to launch an app: "system" would hijack "System Settings".
    static let systemWords: Set<String> = ["sys", "cpu"]
    static let portWords: Set<String> = ["ports"]
    static let killWords: Set<String> = ["kill"]

    public init(state: @escaping @Sendable () -> SystemState,
                processes: @escaping @Sendable () -> [ProcessRef],
                ports: @escaping @Sendable () -> [PortRef],
                controls: SystemControls,
                listLimit: Int = 8) {
        self.state = state; self.processes = processes; self.ports = ports
        self.controls = controls; self.listLimit = listLimit
    }

    public func results(for query: String) -> [SearchResult] {
        guard let q = CommandQuery(query) else { return [] }
        if q.matches(Self.systemWords) { return overview() }
        if q.matches(Self.portWords) { return portList(q) }
        if q.matches(Self.killWords) { return killList(q) }
        return []
    }

    // MARK: sys

    private func overview() -> [SearchResult] {
        controls.warm(.processes)
        let s = state()
        let procs = processes()
        let openMonitor = controls.openActivityMonitor
        let open = SearchAction("Activity Monitor") { openMonitor() }

        let topCPU = procs.max { $0.cpuPercent < $1.cpuPercent }
        var out: [SearchResult] = [
            SearchResult(id: "sys:cpu", title: "CPU",
                         subtitle: topCPU.map { "Top: \($0.name) \(Int($0.cpuPercent.rounded()))%" } ?? "Processor load",
                         icon: .symbol("cpu"), primary: open, accessories: [.value(CommandFormat.percent(s.cpu))]),
            SearchResult(id: "sys:memory", title: "Memory",
                         subtitle: "\(CommandFormat.bytes(s.memoryUsed)) of \(CommandFormat.bytes(s.memoryTotal)) · \(Self.pressure(s.memoryPressure))",
                         icon: .symbol("memorychip"), primary: open,
                         accessories: [.value(CommandFormat.percent(s.memoryTotal > 0 ? Double(s.memoryUsed) / Double(s.memoryTotal) : 0))]),
            SearchResult(id: "sys:network", title: "Network",
                         subtitle: "↓ \(CommandFormat.rate(s.downBytesPerSecond))   ↑ \(CommandFormat.rate(s.upBytesPerSecond))",
                         icon: .symbol("arrow.up.arrow.down"), primary: open),
        ]
        if let b = s.battery {
            out.append(SearchResult(id: "sys:battery", title: "Battery", subtitle: Self.batteryLine(b),
                                    icon: .symbol(b.isCharging ? "battery.100.bolt" : "battery.75"), primary: open,
                                    accessories: [.value("\(b.percent)%")]))
        }
        let top = procs.sorted { $0.cpuPercent > $1.cpuPercent }.prefix(3)
        out += top.map { killRow($0, section: "Top processes") }
        return out
    }

    // MARK: ports

    private func portList(_ q: CommandQuery) -> [SearchResult] {
        controls.warm(.ports)
        let list = ports()
            .filter { q.rest.isEmpty || String($0.port).contains(q.rest) || $0.command.lowercased().contains(q.rest) }
            .sorted { $0.port < $1.port }
            .prefix(listLimit)
        if list.isEmpty {
            return [SearchResult(id: "sys:ports:none", title: "No listening ports",
                                 subtitle: q.rest.isEmpty ? "Nothing is listening on TCP right now" : "None match “\(q.rawRest)”",
                                 icon: .symbol("network"), primary: SearchAction("") {})]
        }
        let openURL = controls.openURL, terminate = controls.terminate
        return list.map { port in
            let url = URL(string: "http://localhost:\(port.port)")
            return SearchResult(
                id: "sys:port:\(port.port)-\(port.pid)",
                title: ":\(port.port)",
                subtitle: "\(port.command) · pid \(port.pid) · \(port.isLocalOnly ? "localhost only" : "all interfaces")",
                icon: .symbol(port.isLocalOnly ? "network" : "globe"),
                primary: SearchAction("Open") { if let url { openURL(url) } },
                secondary: SearchAction.performing("Quit", armed: "Press ⌘↵ again to quit \(port.command)") {
                    Self.isProtected(name: port.command, pid: port.pid)
                        ? "\(port.command) is a system process"
                        : Self.message(for: terminate(port.pid, port.startTime), name: port.command)
                }
            )
        }
    }

    // MARK: kill

    private func killList(_ q: CommandQuery) -> [SearchResult] {
        controls.warm(.processes)
        let matching = processes()
            .filter { q.rest.isEmpty || $0.name.lowercased().contains(q.rest) || String($0.pid) == q.rest }
            .sorted { $0.cpuPercent > $1.cpuPercent }
            .prefix(listLimit)
        if matching.isEmpty {
            return [SearchResult(id: "sys:kill:none", title: q.rest.isEmpty ? "Quit a process" : "No process matches “\(q.rawRest)”",
                                 subtitle: "kill <name>, for example kill node",
                                 icon: .symbol("xmark.circle"), primary: SearchAction("") {})]
        }
        return matching.map { killRow($0, section: nil) }
    }

    /// Core macOS processes: quitting them logs you out or breaks the system, so they are listed but never quit from here.
    static let protectedNames: Set<String> = [
        "launchd", "kernel_task", "WindowServer", "loginwindow", "coreaudiod", "bluetoothd", "configd", "logd", "notifyd",
        "cfprefsd", "securityd", "trustd", "powerd", "fseventsd", "mds", "mds_stores", "opendirectoryd", "diskarbitrationd",
        "UserEventAgent", "coreservicesd", "distnoted", "launchservicesd",
    ]

    static func isProtected(name: String, pid: Int32) -> Bool { pid <= 1 || protectedNames.contains(name) }

    private func killRow(_ p: ProcessRef, section: String?) -> SearchResult {
        let terminate = controls.terminate
        if Self.isProtected(name: p.name, pid: p.pid) {
            return SearchResult(id: "sys:proc:\(p.pid)", title: p.name,
                                subtitle: "pid \(p.pid) · System process, not quit from here",
                                icon: .symbol("lock"), primary: SearchAction("") {}, section: section)
        }
        return SearchResult(
            id: "sys:proc:\(p.pid)",
            title: p.name,
            subtitle: "pid \(p.pid) · CPU \(Int(p.cpuPercent.rounded()))% · \(CommandFormat.bytes(p.memoryBytes))",
            icon: .symbol("xmark.circle"),
            primary: SearchAction.performing("Quit", armed: "Press ↵ again to quit \(p.name)") {
                Self.message(for: terminate(p.pid, p.startTime), name: p.name)
            },
            section: section
        )
    }

    static func message(for outcome: TerminateOutcome, name: String) -> String {
        switch outcome {
        case .sent: "Quit \(name)"
        case .notPermitted: "Not permitted (another user's process)"
        case .exited: "\(name) already exited"
        case .failed: "Couldn't quit \(name)"
        }
    }

    static func pressure(_ level: Int) -> String {
        switch level { case 4: "Critical pressure"; case 2: "Warning pressure"; default: "Normal pressure" }
    }

    static func batteryLine(_ b: BatteryState) -> String {
        var parts: [String] = []
        if b.isCharging {
            parts.append("Charging")
            if let m = b.minutesRemaining, m > 0 { parts.append("\(m / 60)h \(m % 60)m to full") }
        } else if b.onAC {
            parts.append("Plugged in")
        } else if let m = b.minutesRemaining, m > 0 {
            parts.append("\(m / 60)h \(m % 60)m left")
        } else {
            parts.append("On battery")
        }
        if let h = b.health { parts.append("health \(Int((h * 100).rounded()))%") }
        return parts.joined(separator: " · ")
    }
}
