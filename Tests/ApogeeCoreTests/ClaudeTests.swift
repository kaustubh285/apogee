import Foundation
import Testing
@testable import ApogeeCore

private func tempFolder() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("apogee-claude-" + UUID().uuidString, isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func event(_ name: String, id: String = "s1", cwd: String = "/Users/x/dev/notch", message: String? = nil,
                   prompt: String? = nil, type: String? = nil) -> ClaudeHookEvent {
    ClaudeHookEvent(name: name, sessionID: id, cwd: cwd, message: message, prompt: prompt, notificationType: type)
}

@Suite("Claude sessions")
struct ClaudeSessionTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func parsesHookJSON() {
        let json = #"{"session_id":"abc-123","cwd":"/tmp/p","hook_event_name":"Notification","message":"Claude needs your permission to use Bash","notification_type":"permission_prompt"}"#
        let e = ClaudeHookEvent(json: Data(json.utf8))
        #expect(e?.name == "Notification")
        #expect(e?.sessionID == "abc-123")
        #expect(e?.message == "Claude needs your permission to use Bash")
        #expect(e?.notificationType == "permission_prompt")
    }

    @Test func rejectsUnsafeSessionIDs() {
        for bad in ["../../etc/passwd", "a/b", "", "a.b", String(repeating: "a", count: 81), "x y"] {
            let json = #"{"session_id":"\#(bad)","hook_event_name":"Stop"}"#
            #expect(ClaudeHookEvent(json: Data(json.utf8)) == nil)
        }
        #expect(ClaudeHookEvent(json: Data("not json".utf8)) == nil)
        #expect(ClaudeHookEvent(json: Data(#"{"hook_event_name":"Stop"}"#.utf8)) == nil)
    }

    @Test func fullLifecycle() {
        var s = ClaudeSession.apply(event("SessionStart"), to: nil, now: t0, host: ("com.apple.Terminal", "Terminal")).session
        #expect(s?.state == .idle)
        #expect(s?.hostName == "Terminal")

        s = ClaudeSession.apply(event("UserPromptSubmit", prompt: "Review PR 212 and run the tests\nthanks"), to: s, now: t0 + 10, host: nil).session
        #expect(s?.state == .working)
        #expect(s?.title == "Review PR 212 and run the tests")
        #expect(s?.hostBundleID == "com.apple.Terminal")   // kept when a later event has no host

        s = ClaudeSession.apply(event("Notification", message: "Claude needs your permission to use Bash", type: "permission_prompt"), to: s, now: t0 + 20, host: nil).session
        #expect(s?.state == .needsYou)
        #expect(s?.detail == "Claude needs your permission to use Bash")

        s = ClaudeSession.apply(event("PostToolUse"), to: s, now: t0 + 30, host: nil).session
        #expect(s?.state == .working)
        #expect(s?.detail == nil)

        s = ClaudeSession.apply(event("Stop"), to: s, now: t0 + 90, host: nil).session
        #expect(s?.state == .done)
        #expect(s?.stateSince == t0 + 90)

        let end = ClaudeSession.apply(event("SessionEnd"), to: s, now: t0 + 100, host: nil)
        #expect(end.session == nil)
        #expect(end.changed)
    }

    @Test func toolUseWhileWorkingChangesNothing() {
        let s = ClaudeSession(id: "s1", cwd: "/p", state: .working, stateSince: t0, updatedAt: t0)
        let r = ClaudeSession.apply(event("PostToolUse"), to: s, now: t0 + 5, host: nil)
        #expect(!r.changed)
        #expect(r.session == s)
    }

    @Test func idleReminderDoesNotReopenAFinishedSession() {
        let s = ClaudeSession(id: "s1", cwd: "/p", state: .done, stateSince: t0, updatedAt: t0)
        let r = ClaudeSession.apply(event("Notification", message: "Claude is waiting for your input", type: "idle_prompt"), to: s, now: t0 + 60, host: nil)
        #expect(!r.changed)
        #expect(r.session?.state == .done)
    }

    @Test func shortFollowUpKeepsTheTaskTitle() {
        let s = ClaudeSession(id: "s1", cwd: "/p", title: "Refactor notch hover timing", state: .done, stateSince: t0, updatedAt: t0)
        let r = ClaudeSession.apply(event("UserPromptSubmit", prompt: "yes"), to: s, now: t0 + 5, host: nil)
        #expect(r.session?.title == "Refactor notch hover timing")
        #expect(r.session?.state == .working)
    }

    @Test func systemTextIsNotATaskName() {
        let s = ClaudeSession(id: "s1", cwd: "/p/notch", title: "Refactor notch hover timing", state: .working, stateSince: t0, updatedAt: t0)
        let kept = ClaudeSession.apply(event("UserPromptSubmit", prompt: "<task-notification>\nbackground task finished"), to: s, now: t0 + 5, host: nil)
        #expect(kept.session?.title == "Refactor notch hover timing")
        let fresh = ClaudeSession.apply(event("UserPromptSubmit", prompt: "<system-reminder>something</system-reminder>"), to: nil, now: t0, host: nil)
        #expect(fresh.session?.title == nil)
        #expect(fresh.session?.displayTitle == "notch")
        #expect(ClaudeSession.isSystemText("Fix the <div> layout") == false)
        #expect(ClaudeSession.isSystemText("<3 this feature") == false)
    }

    @Test func longPromptsAreShortened() {
        let r = ClaudeSession.apply(event("UserPromptSubmit", prompt: String(repeating: "word ", count: 60)), to: nil, now: t0, host: nil)
        #expect((r.session?.title?.count ?? 0) <= 70)
        #expect(r.session?.title?.hasSuffix("…") == true)
    }

    @Test func subtitlesAndSorting() {
        let working = ClaudeSession(id: "a", cwd: NSHomeDirectory() + "/dev/notch", state: .working, stateSince: t0, updatedAt: t0 + 5)
        let needs = ClaudeSession(id: "b", cwd: "/p/x", state: .needsYou, detail: "Wants to run the test suite", stateSince: t0, updatedAt: t0)
        let done = ClaudeSession(id: "c", cwd: "/p/y", state: .done, stateSince: t0, updatedAt: t0 + 50)
        #expect(ClaudeSession.sorted([done, working, needs]).map(\.id) == ["b", "a", "c"])
        #expect(working.subtitle(now: t0 + 240) == "Running · 4 min · ~/dev/notch")
        #expect(needs.subtitle(now: t0) == "Wants to run the test suite")
        #expect(done.subtitle(now: t0 + 720) == "Done · 12 min ago · /p/y")
        #expect(working.project == "notch")
    }
}

@Suite("Claude store")
struct ClaudeStoreTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func recordsAndReloadsAndFilesArePrivate() throws {
        let folder = tempFolder()
        let store = ClaudeStore(folder: folder.appendingPathComponent("sessions"))
        #expect(store.record(event("UserPromptSubmit", prompt: "Draft release notes for the new build"), now: t0))
        let loaded = store.load(now: t0 + 1)
        #expect(loaded.count == 1)
        #expect(loaded[0].state == .working)
        let attrs = try FileManager.default.attributesOfItem(atPath: store.folder.appendingPathComponent("s1.json").path)
        #expect((attrs[.posixPermissions] as? Int) == 0o600)
    }

    @Test func sessionEndRemovesTheFile() {
        let store = ClaudeStore(folder: tempFolder())
        store.record(event("SessionStart"), now: t0)
        #expect(store.load(now: t0).count == 1)
        store.record(event("SessionEnd"), now: t0 + 1)
        #expect(store.load(now: t0 + 2).isEmpty)
    }

    @Test func staleSessionsAreDropped() {
        let store = ClaudeStore(folder: tempFolder())
        store.record(event("Stop", id: "old-done"), now: t0)
        store.record(event("UserPromptSubmit", id: "old-work", prompt: "A long running task here"), now: t0)
        store.record(event("Stop", id: "fresh-done"), now: t0 + 7 * 3600)
        let loaded = store.load(now: t0 + 7 * 3600 + 60)
        #expect(Set(loaded.map(\.id)) == ["fresh-done", "old-work"])
        #expect(!loaded.map(\.id).contains("old-done"))   // finished more than 6 hours ago
        #expect(loaded.map(\.id).contains("old-work"))    // still inside a day
        #expect(store.load(now: t0 + 25 * 3600).filter { $0.id == "old-work" }.isEmpty)
    }

    @Test func idsCannotEscapeTheFolder() {
        let store = ClaudeStore(folder: tempFolder())
        store.remove("../../something")
        #expect(store.session("../x") == nil)
    }

    @Test func corruptFilesAreIgnored() throws {
        let folder = tempFolder()
        try Data("{ nope".utf8).write(to: folder.appendingPathComponent("bad.json"))
        #expect(ClaudeStore(folder: folder).load().isEmpty)
    }
}

@Suite("Claude hooks in settings.json")
struct ClaudeHooksTests {
    private func file(_ json: String? = nil) throws -> URL {
        let url = tempFolder().appendingPathComponent("settings.json")
        if let json { try Data(json.utf8).write(to: url) }
        return url
    }

    private func read(_ url: URL) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    }

    @Test func installsIntoMissingFile() throws {
        let url = try file()
        #expect(ClaudeHooks.status(settingsURL: url, executable: "/A/Apogee") == .notInstalled)
        try ClaudeHooks.install(settingsURL: url, executable: "/A/Apogee")
        #expect(ClaudeHooks.status(settingsURL: url, executable: "/A/Apogee") == .installed)
        let hooks = try read(url)["hooks"] as! [String: Any]
        #expect(Set(hooks.keys) == Set(ClaudeHooks.events))
    }

    @Test func keepsEverythingElse() throws {
        let url = try file(#"{"model":"opus","permissions":{"allow":["Bash(ls)"]},"hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}],"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"check.sh"}]}]}}"#)
        try ClaudeHooks.install(settingsURL: url, executable: "/A/Apogee")
        let root = try read(url)
        #expect(root["model"] as? String == "opus")
        #expect((root["permissions"] as? [String: Any]) != nil)
        let hooks = root["hooks"] as! [String: Any]
        #expect((hooks["PreToolUse"] as! [Any]).count == 1)
        #expect((hooks["Stop"] as! [Any]).count == 2)   // the user's hook plus ours
        // The first install saved a copy of the original.
        #expect(FileManager.default.fileExists(atPath: url.appendingPathExtension("apogee-backup").path))
    }

    @Test func reinstallingDoesNotDuplicate() throws {
        let url = try file()
        try ClaudeHooks.install(settingsURL: url, executable: "/A/Apogee")
        try ClaudeHooks.install(settingsURL: url, executable: "/A/Apogee")
        let hooks = try read(url)["hooks"] as! [String: Any]
        for event in ClaudeHooks.events { #expect((hooks[event] as! [Any]).count == 1) }
    }

    @Test func movedAppIsOutdated() throws {
        let url = try file()
        try ClaudeHooks.install(settingsURL: url, executable: "/Old/Apogee")
        #expect(ClaudeHooks.status(settingsURL: url, executable: "/New/Apogee") == .outdated)
        try ClaudeHooks.install(settingsURL: url, executable: "/New/Apogee")
        #expect(ClaudeHooks.status(settingsURL: url, executable: "/New/Apogee") == .installed)
    }

    @Test func removeTakesOnlyOurs() throws {
        let url = try file(#"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}]}}"#)
        try ClaudeHooks.install(settingsURL: url, executable: "/A/Apogee")
        try ClaudeHooks.remove(settingsURL: url)
        #expect(ClaudeHooks.status(settingsURL: url, executable: "/A/Apogee") == .notInstalled)
        let hooks = try read(url)["hooks"] as! [String: Any]
        #expect(Set(hooks.keys) == ["Stop"])
        #expect((hooks["Stop"] as! [Any]).count == 1)
    }

    @Test func removeLeavesNoEmptyHooksKey() throws {
        let url = try file(#"{"model":"opus"}"#)
        try ClaudeHooks.install(settingsURL: url, executable: "/A/Apogee")
        try ClaudeHooks.remove(settingsURL: url)
        let root = try read(url)
        #expect(root["hooks"] == nil)
        #expect(root["model"] as? String == "opus")
    }

    @Test func brokenSettingsAreNeverOverwritten() throws {
        let url = try file("{ this is not json")
        #expect(throws: (any Error).self) { try ClaudeHooks.install(settingsURL: url, executable: "/A/Apogee") }
        #expect(try String(contentsOf: url, encoding: .utf8) == "{ this is not json")
    }

    @Test func commandQuotesPathsWithSpacesAndQuotes() {
        #expect(ClaudeHooks.command(executable: "/My Apps/Apogee.app/Contents/MacOS/Apogee") == "'/My Apps/Apogee.app/Contents/MacOS/Apogee' --claude-hook")
        #expect(ClaudeHooks.command(executable: "/o'neil/Apogee").contains("'\\''"))
    }
}

@Suite("Claude rows")
struct ClaudeProviderTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func provider(_ sessions: [ClaudeSession], installed: Bool = true) -> ClaudeProvider {
        ClaudeProvider(sessions: { sessions }, jump: { _ in }, dismiss: { _ in }, openSettings: {}, hooksInstalled: { installed }, now: { t0 + 240 })
    }

    private var sample: [ClaudeSession] {
        [ClaudeSession(id: "w", cwd: "/p/notch", title: "Refactor notch hover timing", state: .working, stateSince: t0, updatedAt: t0),
         ClaudeSession(id: "n", cwd: "/p/api", title: "Review PR 212", state: .needsYou, detail: "Wants to run the test suite", stateSince: t0, updatedAt: t0),
         ClaudeSession(id: "d", cwd: "/p/docs", title: "Draft release notes", state: .done, stateSince: t0, updatedAt: t0)]
    }

    @Test func emptyQueryListsNeedsYouFirstUnderOneHeader() {
        let rows = provider(sample).results(for: "")
        #expect(rows.map(\.title) == ["Review PR 212", "Refactor notch hover timing", "Draft release notes"])
        #expect(rows.compactMap(\.section) == ["Claude"])
        #expect(rows[0].subtitle == "Wants to run the test suite")
        #expect(rows[0].icon == .claude)
    }

    @Test func emptyStateIsQuietWithoutSessions() {
        #expect(provider([]).results(for: "").isEmpty)
        #expect(provider([]).results(for: "safari").isEmpty)
    }

    @Test func claudeKeywordListsSessionsOrExplains() {
        #expect(provider(sample).results(for: "claude").count == 3)
        #expect(provider(sample).results(for: "cla").count == 3)
        #expect(provider(sample).results(for: "cl").isEmpty)
        let none = provider([], installed: false).results(for: "claude")
        #expect(none.count == 1)
        #expect(none[0].subtitle?.contains("Install the hooks") == true)
        #expect(provider([], installed: true).results(for: "claude")[0].subtitle?.contains("once a session starts") == true)
    }

    @Test func projectAndTaskNamesFilter() {
        #expect(provider(sample).results(for: "notch").map(\.id) == ["claude-w"])
        #expect(provider(sample).results(for: "release").map(\.id) == ["claude-d"])
        #expect(provider(sample).results(for: "zzz").isEmpty)
    }

    @Test func actionsAndBadges() {
        let rows = provider(sample).results(for: "")
        #expect(rows[0].primary.title == "Jump")
        #expect(rows[0].secondary?.title == "Dismiss")
        guard case .badge(let text, let emphasized) = rows[0].accessories[0] else { Issue.record("no badge"); return }
        #expect(text == "Needs you")
        #expect(emphasized)
        guard case .badge(_, let calm) = rows[1].accessories[0] else { Issue.record("no badge"); return }
        #expect(!calm)
    }

    @Test func limitsTheEmptyState() {
        let many = (0..<6).map { ClaudeSession(id: "s\($0)", cwd: "/p/\($0)", state: .working, stateSince: t0, updatedAt: t0 + Double($0)) }
        #expect(provider(many).results(for: "").count == 3)
    }

    @Test func settingsCanSwitchItOff() {
        var off = Settings()
        off.disabledFeatures = [.claude]
        let settings = off
        let gated = GatedProvider(.claude, settings: { settings }, provider(sample))
        #expect(gated.results(for: "").isEmpty)
    }
}
