import Foundation
import Testing
@testable import ApogeeCore

private let safari = AppEntry(name: "Safari", path: "/Applications/Safari.app", bundleID: "com.apple.Safari")
private let vscode = AppEntry(name: "Visual Studio Code", path: "/Applications/Visual Studio Code.app", bundleID: "com.vscode")
private let sublime = AppEntry(name: "Sublime Text", path: "/Applications/Sublime Text.app", bundleID: "com.sublime")
private let slack = AppEntry(name: "Slack", path: "/Applications/Slack.app", bundleID: "com.slack")
private let notes = AppEntry(name: "Notes", path: "/Applications/Notes.app", bundleID: "com.notes")
private let all = [safari, vscode, sublime, slack, notes]

@MainActor
private func provider(counts: LaunchCounts = LaunchCounts(fileURL: nil),
                      apps: [AppEntry] = all,
                      limit: Int = 8,
                      open: @escaping @MainActor @Sendable (AppEntry) -> Void = { _ in },
                      reveal: @escaping @MainActor @Sendable (AppEntry) -> Void = { _ in }) -> AppsProvider {
    AppsProvider(apps: { apps }, counts: counts, emptyQueryLimit: limit, open: open, reveal: reveal)
}

@Suite struct FuzzyMatchTests {
    @Test func prefix() { #expect(FuzzyMatch.tier(query: "saf", in: "Safari") == .prefix) }
    @Test func caseAndDiacritics() { #expect(FuzzyMatch.tier(query: "CAFE", in: "Café") == .prefix) }
    @Test func laterWord() { #expect(FuzzyMatch.tier(query: "code", in: "Visual Studio Code") == .wordStart) }
    @Test func initials() { #expect(FuzzyMatch.tier(query: "vsc", in: "Visual Studio Code") == .wordStart) }
    @Test func subsequence() { #expect(FuzzyMatch.tier(query: "vscode", in: "Visual Studio Code") == .subsequence) }
    @Test func noMatch() { #expect(FuzzyMatch.tier(query: "xyz", in: "Safari") == nil) }
    @Test func blankQuery() { #expect(FuzzyMatch.tier(query: "  ", in: "Safari") == nil) }
}

@MainActor
@Suite struct AppsProviderTests {
    @Test func tierBeatsLaunchCount() {
        let heavy = AppEntry(name: "Big Safari Fan", path: "/a", bundleID: "heavy")
        let counts = LaunchCounts(fileURL: nil)
        for _ in 0..<50 { counts.record(heavy.id) }
        let names = provider(counts: counts, apps: [heavy, safari]).results(for: "saf").map(\.title)
        #expect(names == ["Safari", "Big Safari Fan"]) // prefix first, despite 50 launches
    }

    @Test func launchCountBreaksTiesWithinTier() {
        let counts = LaunchCounts(fileURL: nil)
        counts.record(sublime.id); counts.record(sublime.id)
        let names = provider(counts: counts).results(for: "s").map(\.title)
        #expect(names.first == "Sublime Text")
    }

    @Test func nonMatchesAreDropped() {
        #expect(provider().results(for: "zzz").isEmpty)
    }

    @Test func emptyQueryShowsMostLaunched() {
        let counts = LaunchCounts(fileURL: nil)
        counts.record(notes.id); counts.record(notes.id); counts.record(slack.id)
        let names = provider(counts: counts, limit: 2).results(for: "").map(\.title)
        #expect(names == ["Notes", "Slack"])
    }

    @Test func primaryRecordsLaunchAndOpens() {
        let counts = LaunchCounts(fileURL: nil)
        let box = Box()
        let p = provider(counts: counts, open: { box.opened = $0.name })
        p.results(for: "safari")[0].primary.run()
        #expect(counts.count(for: safari.id) == 1)
        #expect(box.opened == "Safari")
    }

    @Test func secondaryRevealsWithoutCounting() {
        let counts = LaunchCounts(fileURL: nil)
        let box = Box()
        let p = provider(counts: counts, reveal: { box.revealed = $0.name })
        p.results(for: "safari")[0].secondary?.run()
        #expect(box.revealed == "Safari")
        #expect(counts.count(for: safari.id) == 0)
    }
}

@MainActor
private final class Box: @unchecked Sendable {
    var opened: String?
    var revealed: String?
}

@Suite struct LaunchCountsTests {
    @Test func persistsToDisk() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("counts-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let a = LaunchCounts(fileURL: url)
        a.record("x"); a.record("x")
        #expect(LaunchCounts(fileURL: url).count(for: "x") == 2)
    }
}

@Suite struct AppScannerTests {
    @Test func scansTopLevelOnlyAndDedupes() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("apps-\(UUID())")
        defer { try? fm.removeItem(at: root) }
        for path in ["One.app", "Two.app", "Folder/Nested.app", "NotAnApp.txt"] {
            try fm.createDirectory(at: root.appendingPathComponent(path).deletingLastPathComponent(), withIntermediateDirectories: true)
            if path.hasSuffix(".app") { try fm.createDirectory(at: root.appendingPathComponent(path), withIntermediateDirectories: true) }
            else { fm.createFile(atPath: root.appendingPathComponent(path).path, contents: Data()) }
        }
        let names = AppScanner.scan(roots: [root, root], extra: []).map(\.name)
        #expect(names == ["One", "Two"])
    }
}
