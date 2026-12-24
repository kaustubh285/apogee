import Foundation

/// One Claude Code session, as last reported by its hooks. Stored as a small JSON file per session.
public struct ClaudeSession: Codable, Equatable, Sendable, Identifiable {
    public enum State: String, Codable, Sendable {
        case needsYou, working, done, idle

        /// Lower sorts first: who needs you, then who is busy, then what finished.
        var rank: Int {
            switch self {
            case .needsYou: 0
            case .working: 1
            case .done: 2
            case .idle: 3
            }
        }

        public var label: String {
            switch self {
            case .needsYou: "Needs you"
            case .working: "Working"
            case .done: "Done"
            case .idle: "Idle"
            }
        }
    }

    public let id: String
    public var cwd: String
    /// The task, from the latest prompt (one line, shortened).
    public var title: String?
    public var state: State
    /// What it wants ("Claude needs your permission to use Bash"), when it needs you.
    public var detail: String?
    public var stateSince: Date
    public var updatedAt: Date
    /// The app the session runs in (Terminal, iTerm, VS Code), so Return can bring it forward.
    public var hostBundleID: String?
    public var hostName: String?

    public init(id: String, cwd: String, title: String? = nil, state: State, detail: String? = nil, stateSince: Date,
                updatedAt: Date, hostBundleID: String? = nil, hostName: String? = nil) {
        self.id = id
        self.cwd = cwd
        self.title = title
        self.state = state
        self.detail = detail
        self.stateSince = stateSince
        self.updatedAt = updatedAt
        self.hostBundleID = hostBundleID
        self.hostName = hostName
    }

    /// The folder the session runs in, such as "notch".
    public var project: String {
        let name = (cwd as NSString).lastPathComponent
        return name.isEmpty || name == "/" ? "Claude" : name
    }

    /// The row title: the task when known, otherwise the project.
    public var displayTitle: String { title ?? project }

    /// `~/dev/notch` for a path under the home folder.
    public var shortPath: String {
        let home = NSHomeDirectory()
        if cwd == home { return "~" }
        if cwd.hasPrefix(home + "/") { return "~" + cwd.dropFirst(home.count) }
        return cwd
    }

    /// The row's second line: what it wants, or how long it has been in its state.
    public func subtitle(now: Date) -> String {
        switch state {
        case .needsYou:
            return detail ?? "Waiting for you"
        case .working:
            return "Running · \(Self.duration(now.timeIntervalSince(stateSince))) · \(shortPath)"
        case .done:
            return "Done · \(Self.duration(now.timeIntervalSince(stateSince))) ago · \(shortPath)"
        case .idle:
            return "Started · \(shortPath)"
        }
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        if s < 60 { return "under a min" }
        if s < 3600 { return "\(s / 60) min" }
        let hours = s / 3600
        return hours == 1 ? "1 hr" : "\(hours) hr"
    }

    public static func sorted(_ sessions: [ClaudeSession]) -> [ClaudeSession] {
        sessions.sorted {
            if $0.state.rank != $1.state.rank { return $0.state.rank < $1.state.rank }
            return $0.updatedAt > $1.updatedAt
        }
    }
}

/// What a hook told us, reduced to the fields we use.
public struct ClaudeHookEvent: Sendable, Equatable {
    public var name: String
    public var sessionID: String
    public var cwd: String
    public var message: String?
    public var prompt: String?
    public var notificationType: String?

    /// Parses the JSON Claude Code sends a hook on stdin. nil when it is not an event we understand.
    public init?(json: Data) {
        guard json.count <= 1_000_000,
              let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let name = object["hook_event_name"] as? String,
              let id = object["session_id"] as? String, Self.isSafeID(id) else { return nil }
        self.name = name
        self.sessionID = id
        self.cwd = (object["cwd"] as? String) ?? ""
        self.message = object["message"] as? String
        self.prompt = object["prompt"] as? String
        self.notificationType = object["notification_type"] as? String
    }

    public init(name: String, sessionID: String, cwd: String = "", message: String? = nil, prompt: String? = nil, notificationType: String? = nil) {
        self.name = name
        self.sessionID = sessionID
        self.cwd = cwd
        self.message = message
        self.prompt = prompt
        self.notificationType = notificationType
    }

    /// The id becomes a file name, so only plain characters are allowed: no slashes, no dots.
    public static func isSafeID(_ id: String) -> Bool {
        guard !id.isEmpty, id.count <= 80 else { return false }
        return id.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) || $0 == "-" || $0 == "_" }
    }
}

extension ClaudeSession {
    /// The state machine. Returns the session after the event, nil when it has ended, and `self`
    /// (unchanged) when the event does not matter.
    static func apply(_ event: ClaudeHookEvent, to existing: ClaudeSession?, now: Date,
                      host: (bundleID: String, name: String)?) -> (session: ClaudeSession?, changed: Bool) {
        if event.name == "SessionEnd" { return (nil, existing != nil) }

        var session = existing ?? ClaudeSession(id: event.sessionID, cwd: event.cwd, state: .idle, stateSince: now, updatedAt: now)
        if !event.cwd.isEmpty { session.cwd = event.cwd }
        if let host { session.hostBundleID = host.bundleID; session.hostName = host.name }

        func set(_ state: State, _ detail: String?) {
            if session.state != state { session.stateSince = now }
            session.state = state
            session.detail = detail
        }

        switch event.name {
        case "SessionStart":
            if existing == nil { set(.idle, nil) }
        case "UserPromptSubmit":
            // Background-task notices and other tagged system text ("<task-notification>") are not a task name.
            if !Self.isSystemText(event.prompt), let title = Self.oneLine(event.prompt, limit: 70), title.count >= 12 || session.title == nil { session.title = title }
            set(.working, nil)
        case "Notification":
            // "Waiting for your input" comes a minute after a session finishes: not worth interrupting for.
            if event.notificationType == "idle_prompt", session.state == .done { return (existing, false) }
            set(.needsYou, Self.oneLine(event.message, limit: 140))
        case "PostToolUse":
            // You answered a permission prompt and the tool ran: the session is busy again.
            guard session.state == .needsYou else { return (existing, false) }
            set(.working, nil)
        case "Stop":
            set(.done, nil)
        default:
            return (existing, false)
        }
        session.updatedAt = now
        return (session, true)
    }

    /// Text Claude Code injects as a prompt, which starts with an XML-style tag such as `<task-notification>`.
    static func isSystemText(_ text: String?) -> Bool {
        guard let text else { return false }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix("<"), let close = t.firstIndex(of: ">") else { return false }
        let name = t[t.index(after: t.startIndex)..<close]
        return !name.isEmpty && name.count <= 40 && name.allSatisfy { $0.isLetter || $0 == "-" || $0 == "_" || $0 == "/" }
    }

    static func oneLine(_ text: String?, limit: Int) -> String? {
        guard let text else { return nil }
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return nil }
        return trimmed.count > limit ? String(trimmed.prefix(limit - 1)) + "…" : trimmed
    }
}
