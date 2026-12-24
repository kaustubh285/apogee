import AppKit
import ApogeeCore
import Darwin

/// `Apogee --claude-hook`: what Claude Code runs for each hook event. It reads the event from stdin,
/// updates one small file, and exits, all before any window or menu exists. It never prints and always
/// exits 0, so it can never block or break a Claude session.
enum ClaudeHookRunner {
    static func runIfRequested() {
        guard CommandLine.arguments.contains(ClaudeHooks.marker) else { return }
        let input = FileHandle.standardInput.readDataToEndOfFile()
        if let event = ClaudeHookEvent(json: input), isEnabled() {
            let store = ClaudeStore(folder: ClaudeStore.folder(in: supportFolder))
            // PostToolUse fires for every tool call: only look further when a session is waiting on you.
            if event.name != "PostToolUse" || store.session(event.sessionID)?.state == .needsYou {
                store.record(event, host: event.name == "SessionStart" || event.name == "UserPromptSubmit" ? hostApp() : nil)
            }
        }
        exit(0)
    }

    private static var supportFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Apogee", isDirectory: true)
    }

    /// Off in Settings means off here too: nothing from your prompts is written down.
    private static func isEnabled() -> Bool {
        guard let data = try? Data(contentsOf: supportFolder.appendingPathComponent("settings.json")),
              let settings = try? JSONDecoder().decode(Settings.self, from: data) else { return true }
        return settings.isEnabled(.claude)
    }

    /// The app this session runs in: the nearest ancestor process that is a regular app (Terminal, iTerm, VS Code).
    private static func hostApp() -> (bundleID: String, name: String)? {
        var pid = getppid()
        for _ in 0..<12 where pid > 1 {
            if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular, let id = app.bundleIdentifier {
                return (id, app.localizedName ?? id)
            }
            pid = parent(of: pid)
        }
        return nil
    }

    private static func parent(of pid: pid_t) -> pid_t {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return 0 }
        return info.kp_eproc.e_ppid
    }
}
