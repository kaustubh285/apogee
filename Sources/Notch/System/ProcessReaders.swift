import Darwin
import Foundation

/// A process as it was when listed: the PID plus its start time, so a later kill can
/// verify it is still the same process and not a new one that reused the PID.
struct ProcessIdentity: Equatable {
    let pid: Int32
    let startTime: UInt64
}

struct ProcessRow: Identifiable, Equatable {
    let pid: Int32
    let identity: ProcessIdentity?
    let name: String
    let cpuPercent: Double
    let memoryBytes: UInt64
    var id: Int32 { pid }
}

struct ListeningPort: Identifiable, Equatable {
    let port: Int
    let pid: Int32
    let identity: ProcessIdentity?
    let command: String
    /// True when bound only to loopback (127.0.0.1 / ::1).
    let isLocalOnly: Bool
    var id: String { "\(port)-\(pid)" }
}

enum ProcessReaders {
    /// Top processes by CPU, via `ps` (as Stats does). Runs off the main thread.
    static func topProcesses(limit: Int = 3) -> [ProcessRow] {
        guard let out = Shell.run("/bin/ps", ["-Aceo", "pid=,pcpu=,rss=,comm=", "-r"]) else { return [] }
        var rows: [ProcessRow] = []
        let ownPID = ProcessInfo.processInfo.processIdentifier
        for line in out.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4,
                  let pid = Int32(parts[0]),
                  let cpu = Double(parts[1]),
                  let rssKB = UInt64(parts[2]) else { continue }
            let name = String(parts[3])
            if pid == ownPID || name == "ps" { continue }
            rows.append(ProcessRow(pid: pid, identity: identity(of: pid), name: name, cpuPercent: cpu, memoryBytes: rssKB * 1024))
            if rows.count == limit { break }
        }
        return rows
    }

    /// TCP listening sockets owned by the current user (no root needed for our own processes).
    static func listeningPorts() -> [ListeningPort] {
        guard let out = Shell.run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fpcn"], timeout: 4) else { return [] }
        var result: [Int: ListeningPort] = [:]
        var pid: Int32 = 0
        var command = ""
        for line in out.split(separator: "\n") {
            guard let tag = line.first else { continue }
            let value = String(line.dropFirst())
            switch tag {
            case "p": pid = Int32(value) ?? 0
            case "c": command = value
            case "n":
                // e.g. "*:8000", "127.0.0.1:5432", "[::1]:3000"
                guard let colon = value.lastIndex(of: ":"), let port = Int(value[value.index(after: colon)...]) else { continue }
                let host = String(value[..<colon])
                let local = host == "127.0.0.1" || host == "[::1]" || host == "localhost"
                if let existing = result[port], !existing.isLocalOnly { continue }
                result[port] = ListeningPort(port: port, pid: pid, identity: identity(of: pid), command: command, isLocalOnly: local)
            default: break
            }
        }
        return result.values
            .filter { $0.port < 49152 && !systemListeners.contains($0.command) }
            .map { port in
                port.command.hasPrefix("com.docker")
                    ? ListeningPort(port: port.port, pid: port.pid, identity: port.identity, command: "docker", isLocalOnly: port.isLocalOnly)
                    : port
            }
            .sorted { $0.port < $1.port }
    }

    /// macOS daemons that hold ports but are never what a developer is looking for
    /// (ControlCenter is AirPlay Receiver on :5000/:7000). Ephemeral ports (49152+) are hidden too.
    private static let systemListeners: Set<String> = ["ControlCenter", "rapportd", "sharingd", "identityservicesd", "launchd"]

    /// PID plus start time (microseconds since the epoch), via proc_pidinfo.
    static func identity(of pid: Int32) -> ProcessIdentity? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return ProcessIdentity(pid: pid, startTime: info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec)
    }

    enum KillResult { case sent, notPermitted, exited, failed }

    /// Polite SIGTERM. Only ever called from an explicit, confirmed click, and only if the
    /// PID still belongs to the process that was listed (same start time).
    static func terminate(_ target: ProcessIdentity) -> KillResult {
        let pid = target.pid
        guard pid > 1, pid != ProcessInfo.processInfo.processIdentifier else { return .failed }
        guard let current = identity(of: pid) else { return .exited }
        guard current == target else { return .exited }
        if kill(pid, SIGTERM) == 0 { return .sent }
        return errno == EPERM ? .notPermitted : .failed
    }
}

enum Shell {
    /// Runs a binary and returns stdout, or nil on failure/timeout.
    static func run(_ path: String, _ args: [String], timeout: TimeInterval = 3) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }

        let killer = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        killer.cancel()
        guard process.terminationReason == .exit else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
