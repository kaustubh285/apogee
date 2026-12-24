import Foundation

/// Adds Apogee's hooks to Claude Code's settings file, and takes them out again. Only ever touches
/// entries whose command contains the `--claude-hook` marker; everything else in the file is kept.
public enum ClaudeHooks {
    /// The events Apogee listens to.
    public static let events = ["SessionStart", "UserPromptSubmit", "Notification", "PostToolUse", "Stop", "SessionEnd"]
    public static let marker = "--claude-hook"

    public enum Status: Equatable, Sendable {
        case notInstalled, installed, outdated   // outdated: installed, but for another copy of the app or a missing event
    }

    public static func command(executable: String) -> String {
        "'" + executable.replacingOccurrences(of: "'", with: "'\\''") + "' " + marker
    }

    public static var defaultSettingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }

    // MARK: Reading

    private static func load(_ url: URL) throws -> [String: Any] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        if data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) { return [:] }
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw HookError.notAnObject }
        return object
    }

    public enum HookError: Error, Equatable { case notAnObject, unreadable }

    private static func ours(_ entry: Any) -> Bool {
        guard let group = entry as? [String: Any], let hooks = group["hooks"] as? [[String: Any]] else { return false }
        return hooks.contains { ($0["command"] as? String)?.contains(marker) == true }
    }

    public static func status(settingsURL: URL, executable: String) -> Status {
        guard let root = try? load(settingsURL), let hooks = root["hooks"] as? [String: Any] else { return .notInstalled }
        let wanted = command(executable: executable)
        var found = 0, current = 0
        for event in events {
            guard let groups = hooks[event] as? [Any], groups.contains(where: ours) else { continue }
            found += 1
            let hasCurrent = groups.contains { group in
                guard let g = group as? [String: Any], let list = g["hooks"] as? [[String: Any]] else { return false }
                return list.contains { ($0["command"] as? String) == wanted }
            }
            if hasCurrent { current += 1 }
        }
        if found == 0 { return .notInstalled }
        return current == events.count && found == events.count ? .installed : .outdated
    }

    // MARK: Writing

    /// Installs (or refreshes) the hooks. The first time, the original file is copied to `settings.json.apogee-backup`.
    @discardableResult
    public static func install(settingsURL: URL, executable: String) throws -> Bool {
        var root = try load(settingsURL)
        var hooks = (root["hooks"] as? [String: Any]) ?? [:]
        for event in events {
            var groups = ((hooks[event] as? [Any]) ?? []).filter { !ours($0) }
            groups.append(["hooks": [["type": "command", "command": command(executable: executable), "timeout": 5]]])
            hooks[event] = groups
        }
        root["hooks"] = hooks
        return try write(root, to: settingsURL, backup: true)
    }

    @discardableResult
    public static func remove(settingsURL: URL) throws -> Bool {
        var root = try load(settingsURL)
        guard var hooks = root["hooks"] as? [String: Any] else { return false }
        var changed = false
        for (event, value) in hooks {
            guard let groups = value as? [Any], groups.contains(where: ours) else { continue }
            let kept = groups.filter { !ours($0) }
            if kept.isEmpty { hooks.removeValue(forKey: event) } else { hooks[event] = kept }
            changed = true
        }
        guard changed else { return false }
        if hooks.isEmpty { root.removeValue(forKey: "hooks") } else { root["hooks"] = hooks }
        return try write(root, to: settingsURL, backup: false)
    }

    private static func write(_ root: [String: Any], to url: URL, backup: Bool) throws -> Bool {
        let fm = FileManager.default
        let target = url.resolvingSymlinksInPath()
        let existing = fm.fileExists(atPath: target.path)
        if backup, existing {
            let copy = target.appendingPathExtension("apogee-backup")
            if !fm.fileExists(atPath: copy.path) { try? fm.copyItem(at: target, to: copy) }
        }
        let permissions = (try? fm.attributesOfItem(atPath: target.path))?[.posixPermissions]
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: target, options: .atomic)
        if let permissions { try? fm.setAttributes([.posixPermissions: permissions], ofItemAtPath: target.path) }
        return true
    }
}
