import Foundation

/// The folder of per-session files that Claude Code's hooks write and Apogee reads.
/// The hook process and the app never talk directly: a file changes, the app notices.
public struct ClaudeStore: Sendable {
    public let folder: URL

    /// A finished session stays visible this long; anything untouched for a day is dropped.
    public static let doneLifetime: TimeInterval = 6 * 3600
    public static let maxAge: TimeInterval = 24 * 3600

    public init(folder: URL) { self.folder = folder }

    public static func folder(in support: URL) -> URL {
        support.appendingPathComponent("claude", isDirectory: true).appendingPathComponent("sessions", isDirectory: true)
    }

    private func url(_ id: String) -> URL { folder.appendingPathComponent(id + ".json") }

    private static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }

    private static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }

    public func session(_ id: String) -> ClaudeSession? {
        guard ClaudeHookEvent.isSafeID(id), let data = try? Data(contentsOf: url(id)) else { return nil }
        return try? Self.decoder().decode(ClaudeSession.self, from: data)
    }

    /// The live sessions, most urgent first. Stale files are deleted as they are found.
    public func load(now: Date = Date()) -> [ClaudeSession] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        var sessions: [ClaudeSession] = []
        for name in names where name.hasSuffix(".json") {
            let id = String(name.dropLast(5))
            guard let session = session(id) else { continue }
            let age = now.timeIntervalSince(session.updatedAt)
            if age > Self.maxAge || (session.state == .done && age > Self.doneLifetime) {
                remove(id)
            } else {
                sessions.append(session)
            }
        }
        return ClaudeSession.sorted(sessions)
    }

    public func remove(_ id: String) {
        guard ClaudeHookEvent.isSafeID(id) else { return }
        try? FileManager.default.removeItem(at: url(id))
    }

    /// Applies a hook event to its session file. Returns true when something was written or removed.
    @discardableResult
    public func record(_ event: ClaudeHookEvent, now: Date = Date(), host: (bundleID: String, name: String)? = nil) -> Bool {
        let result = ClaudeSession.apply(event, to: session(event.sessionID), now: now, host: host)
        guard result.changed else { return false }
        guard let session = result.session else { remove(event.sessionID); return true }
        guard let data = try? Self.encoder().encode(session) else { return false }
        PrivateFile.write(data, to: url(session.id))
        return true
    }
}
