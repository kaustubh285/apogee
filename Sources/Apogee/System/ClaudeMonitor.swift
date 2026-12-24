import AppKit
import ApogeeCore

/// Claude Code sessions, kept current by watching the sessions folder. The hooks write a file, the
/// folder changes, this reloads. Nothing polls.
@MainActor
final class ClaudeMonitor: ObservableObject {
    let store: ClaudeStore
    @Published private(set) var sessions: [ClaudeSession] = []
    /// Finished sessions older than this have been seen (the launcher was opened since).
    @Published private(set) var seenAt = Date()
    @Published private(set) var hooks: ClaudeHooks.Status = .notInstalled
    @Published private(set) var hooksError: String?

    private var source: DispatchSourceFileSystemObject?
    private var reloadWork: DispatchWorkItem?
    private(set) var isEnabled = true

    init(folder: URL) { store = ClaudeStore(folder: folder) }

    // MARK: Watching

    func start() {
        try? FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        let fd = open(store.folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .delete, .rename], queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.scheduleReload() } }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
        refreshHooks()
        reload()
    }

    func setEnabled(_ on: Bool) {
        guard on != isEnabled else { return }
        isEnabled = on
        reload()
    }

    /// Hooks fire in bursts (prompt, tool, stop within a second): settle briefly.
    private func scheduleReload() {
        reloadWork?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.reload() } }
        reloadWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    func reload() {
        let list = isEnabled ? store.load() : []
        if list != sessions { sessions = list }
    }

    // MARK: What the notch and footer show

    /// A session needs you, or one finished since the launcher was last opened.
    var attentionSession: ClaudeSession? {
        guard isEnabled else { return nil }
        if let needs = sessions.first(where: { $0.state == .needsYou }) { return needs }
        return sessions.first { $0.state == .done && $0.updatedAt > seenAt }
    }

    var needsYouCount: Int { sessions.filter { $0.state == .needsYou }.count }

    /// One line for the glance and the footer: "Review PR 212 · Wants to run the test suite".
    var attentionLine: String? {
        guard let s = attentionSession else { return nil }
        if s.state == .needsYou { return s.displayTitle + " · " + (s.detail ?? "Needs you") }
        return s.displayTitle + " · Done"
    }

    var footerText: String? {
        guard let s = attentionSession else { return nil }
        if s.state == .needsYou {
            let n = needsYouCount
            return n > 1 ? "Claude · \(n) need you" : "Claude needs you"
        }
        return "Claude finished"
    }

    /// Opening the launcher counts as having seen what finished.
    func markSeen() {
        guard sessions.contains(where: { $0.state == .done && $0.updatedAt > seenAt }) else { return }
        seenAt = Date()
    }

    // MARK: Actions

    func dismiss(_ id: String) {
        store.remove(id)
        reload()
    }

    /// Brings forward the app the session runs in (Terminal, iTerm, VS Code).
    func jump(_ session: ClaudeSession) {
        guard let bundleID = session.hostBundleID,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { return }
        app.activate()
    }

    // MARK: Hooks in Claude Code's settings

    static var executablePath: String { Bundle.main.executablePath ?? CommandLine.arguments[0] }

    func refreshHooks() {
        hooks = ClaudeHooks.status(settingsURL: ClaudeHooks.defaultSettingsURL, executable: Self.executablePath)
    }

    func installHooks() {
        do {
            try ClaudeHooks.install(settingsURL: ClaudeHooks.defaultSettingsURL, executable: Self.executablePath)
            hooksError = nil
        } catch {
            hooksError = "Claude Code's settings.json could not be read as JSON, so it was left alone."
        }
        refreshHooks()
    }

    func removeHooks() {
        do {
            try ClaudeHooks.remove(settingsURL: ClaudeHooks.defaultSettingsURL)
            hooksError = nil
        } catch {
            hooksError = "Claude Code's settings.json could not be read as JSON, so it was left alone."
        }
        refreshHooks()
    }
}
