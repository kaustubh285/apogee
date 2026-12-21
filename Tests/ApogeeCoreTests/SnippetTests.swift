import Foundation
import Testing
@testable import ApogeeCore

private final class Log: @unchecked Sendable {
    private let lock = NSLock(); private var items: [String] = []
    func add(_ s: String) { lock.withLock { items.append(s) } }
    var all: [String] { lock.withLock { items } }
}

// Dec 21, 2026 19:52 UTC
private let moment = Date(timeIntervalSince1970: 1_797_882_720)

@MainActor
private func provider(_ snippets: [String: String], log: Log = Log(), clipboard: String? = nil) -> SnippetsProvider {
    SnippetsProvider(snippets: { snippets }, now: { moment },
                     copy: { log.add("copy:\($0)") }, paste: { log.add("paste:\($0)") },
                     editFile: { log.add("edit") },
                     add: { log.add("add:\($0)=\($1)") }, remove: { log.add("remove:\($0)") },
                     clipboard: { clipboard })
}

@Suite struct SnippetExpanderTests {
    @Test func expandsDateAndTime() {
        let utc = TimeZone(identifier: "UTC")!
        #expect(SnippetExpander.expand("Sent {date} at {time}", now: moment, timeZone: utc) == "Sent Dec 21, 2026 at 7:52 PM")
    }

    @Test func leavesOtherTextAlone() {
        #expect(SnippetExpander.expand("{unknown} {", now: moment) == "{unknown} {")
        #expect(SnippetExpander.expand("plain", now: moment) == "plain")
    }
}

@MainActor
@Suite struct SnippetsProviderTests {
    @Test func exactTriggerShowsTheSnippet() {
        let r = provider(["kdw": "https://example.com/portfolio"]).results(for: "kdw")
        #expect(r.count == 1)
        #expect(r[0].title == "https://example.com/portfolio")
        #expect(r[0].subtitle == "Snippet · kdw")
        #expect(r[0].primary.title == "Copy")
        #expect(r[0].alternate?.title == "Paste")
    }

    @Test func caseInsensitiveButNeverPrefix() {
        let p = provider(["kdw": "x"])
        #expect(p.results(for: "KDW").count == 1)
        #expect(p.results(for: "kd").isEmpty)
        #expect(p.results(for: "kdwx").isEmpty)
    }

    @Test func returnCopiesAndOptionReturnPastes() {
        let log = Log()
        let r = provider(["kdw": "link"], log: log).results(for: "kdw")[0]
        r.primary.run()
        r.alternate?.run()
        #expect(log.all == ["copy:link", "paste:link"])
    }

    @Test func placeholdersExpandWhenRun() {
        let log = Log()
        let r = provider([";d": "on {date}"], log: log).results(for: ";d")[0]
        r.primary.run()
        #expect(log.all.first?.hasPrefix("copy:on Dec 2") == true)   // Dec 21 or 22 depending on the zone
    }

    @Test func multilineShowsFirstLine() {
        let r = provider(["sig": "Best,\nKD"]).results(for: "sig")[0]
        #expect(r.title == "Best,")
        #expect(r.subtitle == "Snippet · sig · multiple lines")
    }

    @Test func snipListsAndFilters() {
        let p = provider(["a": "one", "b": "two", "c": "three"])
        let all = p.results(for: "snip")
        #expect(all.map(\.id) == ["snippet:edit", "snippet:a", "snippet:b", "snippet:c"])
        #expect(all[0].subtitle?.contains("snip add") == true)
        #expect(p.results(for: "snip tw").map(\.id) == ["snippet:edit", "snippet:b"])
    }

    @Test func snipEditOpensTheFile() {
        let log = Log()
        let r = provider([:], log: log).results(for: "snip edit")
        #expect(r.map(\.id) == ["snippet:edit"])
        r[0].primary.run()
        #expect(log.all == ["edit"])
    }

    @Test func addWithTypedText() {
        let log = Log()
        let r = provider([:], log: log).results(for: "snip add KDW https://x.dev/a  b")
        #expect(r.count == 1)
        #expect(r[0].title == "Add snippet “kdw”")
        #expect(r[0].subtitle == "https://x.dev/a  b")      // text keeps its spacing
        r[0].primary.run()
        #expect(log.all == ["add:kdw=https://x.dev/a  b"])
    }

    @Test func addFromClipboardReadsItOnlyWhenRun() {
        let log = Log()
        let r = provider([:], log: log, clipboard: "  copied link \n").results(for: "snip add kdw")
        #expect(r[0].title == "Add snippet “kdw” from the clipboard")
        #expect(log.all.isEmpty)
        r[0].primary.run()
        #expect(log.all == ["add:kdw=copied link"])
    }

    @Test func addOverExistingSaysReplace() {
        let r = provider(["kdw": "old"]).results(for: "snip add kdw new")
        #expect(r[0].title == "Replace snippet “kdw”")
    }

    @Test func addWithNothingShowsHelp() {
        let r = provider([:]).results(for: "snip add")
        #expect(r[0].title == "Add a snippet")
        #expect(r[0].primary.title.isEmpty)
    }

    @Test func removeListsMatchesAndRemoves() {
        let log = Log()
        let p = provider(["kdw": "link", "sig": "Best"], log: log)
        #expect(p.results(for: "snip remove").map(\.id) == ["snippet:remove:kdw", "snippet:remove:sig"])
        let r = p.results(for: "snip rm kd")
        #expect(r.map(\.id) == ["snippet:remove:kdw"])
        r[0].primary.run()
        #expect(log.all == ["remove:kdw"])
        #expect(p.results(for: "snip delete zzz")[0].title == "No snippet matches “zzz”")
    }

    @Test func unrelatedQueriesGiveNothing() {
        #expect(provider(["kdw": "x"]).results(for: "safari").isEmpty)
        #expect(provider(["kdw": "x"]).results(for: "").isEmpty)
    }

    @Test func footerShowsPasteKey() {
        let vm = SearchViewModel(providers: [provider(["kdw": "x"])])
        vm.query = "kdw"
        #expect(vm.footerKeys.contains(.init("⌥↵", "Paste")))
    }
}

@Suite struct SnippetStoreTests {
    @Test func seedsReloadsAndKeepsLastGoodOnBadJSON() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("snip-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("snippets.json")

        let store = SnippetStore(fileURL: url)
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(store.all[";date"] == "{date}")

        try Data(#"{"KDW":"https://x.dev"," ":"blank"}"#.utf8).write(to: url)
        store.reload()
        #expect(store.all == ["kdw": "https://x.dev"])     // folded, blank trigger dropped

        try Data("{oops".utf8).write(to: url)
        store.reload()
        #expect(store.all == ["kdw": "https://x.dev"])     // keeps last good

        store.set("Sig", to: "Best,\nKD")
        store.remove("KDW")
        #expect(SnippetStore(fileURL: url).all == ["sig": "Best,\nKD"])   // written to disk, triggers folded
        #expect(!(String(data: try Data(contentsOf: url), encoding: .utf8) ?? "").contains("\\/"))
    }
}
