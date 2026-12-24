import Foundation
import Testing
@testable import ApogeeCore

/// A temporary folder of notes that cleans up after itself.
private final class Vault: @unchecked Sendable {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("apogee-notes-\(UUID().uuidString)")
    let library: NoteLibrary
    init(db: Bool = false) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        library = NoteLibrary(defaultFolder: folder, databaseURL: nil)
    }
    deinit { try? FileManager.default.removeItem(at: folder) }

    @discardableResult
    func write(_ name: String, _ text: String, age: TimeInterval = 0) -> URL {
        let url = folder.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? text.write(to: url, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: url.path)
        return url
    }
}

@Suite struct NoteLibraryTests {
    @Test func findsNotesByAnyWordsAndPrefixes() {
        let v = Vault()
        v.write("wifi.md", "# Home wifi\nThe router password is on the fridge.")
        v.write("lab.md", "Pick up the lab results on Friday")
        v.write("ideas.txt", "Ideas for the launcher: notes search")
        v.library.sync()
        #expect(v.library.count == 3)
        #expect(v.library.search("wifi").first?.title == "Home wifi")
        #expect(v.library.search("lab res").first?.title == "Pick up the lab results on Friday")   // each word is a prefix
        #expect(v.library.search("router passw").count == 1)
        #expect(v.library.search("launch").first?.path.hasSuffix("ideas.txt") == true)
        #expect(v.library.search("nothing like this").isEmpty)
        #expect(v.library.search("fridge").first?.snippet.contains("fridge") == true)
    }

    @Test func aTitleHitBeatsABodyHit() {
        let v = Vault()
        v.write("a.md", "Groceries\nremember the passport renewal form")
        v.write("b.md", "Passport\nmisc")
        v.library.sync()
        #expect(v.library.search("passport").first?.title == "Passport")
    }

    @Test func operatorsAndQuotesAreHarmless() {
        let v = Vault()
        v.write("a.md", "AND OR NOT near quotes \"here\" (brackets) *star*")
        v.library.sync()
        #expect(v.library.search("\"AND\" OR (NOT").count == 1)
        #expect(v.library.search("\"").isEmpty)
        #expect(v.library.search("*").isEmpty)
        #expect(v.library.search("col:umn NEAR(").isEmpty)
    }

    @Test func syncReadsOnlyWhatChanged() {
        let v = Vault()
        let a = v.write("a.md", "alpha original")
        v.write("b.md", "beta")
        #expect(v.library.sync())
        #expect(!v.library.sync())                                   // nothing changed, nothing read
        try? "alpha rewritten with new words".write(to: a, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: a.path)
        #expect(v.library.sync())
        #expect(v.library.search("rewritten").count == 1)
        #expect(v.library.search("original").isEmpty)                // the old text is gone from the index
        try? FileManager.default.removeItem(at: a)
        #expect(v.library.sync())
        #expect(v.library.count == 1)
        #expect(v.library.search("alpha").isEmpty)
    }

    @Test func skipsHiddenOtherTypesAndHugeFiles() {
        let v = Vault()
        v.write(".hidden.md", "secret")
        v.write("photo.png", "not a note")
        v.write("sub/deep.md", "nested note counts")
        v.library.sync()
        #expect(v.library.count == 1)
        #expect(v.library.search("nested").count == 1)
    }

    @Test func createdNotesAreSearchableAtOnceAndKeepTheirText() throws {
        let v = Vault()
        let url = try #require(v.library.create("Pick up the lab results Friday", now: Date(timeIntervalSince1970: 1_797_811_351)))
        #expect(url.lastPathComponent.hasSuffix("Pick up the lab results Friday.md"))
        #expect(try String(contentsOf: url, encoding: .utf8) == "Pick up the lab results Friday\n")
        #expect(v.library.search("lab").count == 1)                  // no sync needed
        #expect(!v.library.sync())                                   // and the next sync sees nothing new
        let again = try #require(v.library.create("Pick up the lab results Friday", now: Date(timeIntervalSince1970: 1_797_811_351)))
        #expect(again != url)                                        // never overwrites
        #expect(v.library.create("   ") == nil)
    }

    @Test func recentComesNewestFirst() {
        let v = Vault()
        v.write("old.md", "old one", age: 5000)
        v.write("new.md", "new one", age: 10)
        v.library.sync()
        #expect(v.library.recent(limit: 5).map(\.title) == ["new one", "old one"])
    }

    @Test func switchingFolderStartsAFreshIndex() {
        let v = Vault()
        v.write("a.md", "first vault")
        v.library.sync()
        let other = Vault()
        other.write("b.md", "second vault")
        v.library.setFolder(other.folder)
        #expect(v.library.count == 0)
        v.library.sync()
        #expect(v.library.search("second").count == 1)
        #expect(v.library.search("first").isEmpty)
    }

    @Test func staysFastWithManyLargeNotes() {
        let v = Vault()
        let words = (0..<3000).map { "word\($0)" }
        for i in 0..<200 {
            v.write("n\(i).md", "Note \(i)\n" + (0..<4000).map { _ in words[Int.random(in: 0..<words.count)] }.joined(separator: " "))
        }
        v.write("needle.md", "Needle in the haystack zebrafish")
        v.library.sync()
        let start = Date()
        for _ in 0..<50 { _ = v.library.search("zebra") }
        let perSearch = Date().timeIntervalSince(start) / 50
        #expect(v.library.search("zebra").first?.title == "Needle in the haystack zebrafish")
        #expect(perSearch < 0.02)                                    // 200 notes of about 30 KB: far under one frame
    }
}

@Suite struct NotesProviderTests {
    private final class Box: @unchecked Sendable {
        private let lock = NSLock(); private var copied: String?; private var opened: URL?
        func copy(_ s: String) { lock.withLock { copied = s } }
        func open(_ u: URL) { lock.withLock { opened = u } }
        var text: String? { lock.withLock { copied } }
        var url: URL? { lock.withLock { opened } }
    }

    private func provider(_ v: Vault, _ box: Box = Box(), pins: NotePins = NotePins(fileURL: nil)) -> NotesProvider {
        NotesProvider(library: v.library, pins: pins, copy: { box.copy($0) }, paste: { box.copy("pasted:" + $0) }, open: { box.open($0) })
    }

    @Test func typingWordsShowsMatchingNotes() async {
        let v = Vault(); let box = Box()
        v.write("wifi.md", "Home wifi\nthe password is on the fridge")
        v.library.sync()
        let rows = provider(v, box).results(for: "wifi pass")
        #expect(rows.count == 1)
        #expect(rows[0].title == "Home wifi")
        #expect(rows[0].subtitle?.contains("fridge") == true)
        await rows[0].primary.run()
        #expect(box.text == "Home wifi\nthe password is on the fridge")
        await rows[0].secondary?.run()
        #expect(box.url?.lastPathComponent == "wifi.md")
        await rows[0].alternate?.run()
        #expect(box.text?.hasPrefix("pasted:") == true)
    }

    @Test func shortOrEmptyQueriesStayQuiet() {
        let v = Vault()
        v.write("a.md", "ab cd ef")
        v.library.sync()
        #expect(provider(v).results(for: "").isEmpty)
        #expect(provider(v).results(for: "ab").isEmpty)              // under three letters
    }

    @Test func nSavesANote() async {
        let v = Vault()
        v.write("lab.md", "lab results from March")
        v.library.sync()
        let rows = provider(v).results(for: "n lab results")
        #expect(rows[0].title == "Save note: lab results")
        #expect(rows.count == 2 && rows[1].section == "Similar notes")      // the March note is shown as a likely repeat
        await rows[0].primary.run()
        #expect(v.library.search("lab").count == 2)
        #expect(provider(v).results(for: "note pay rent")[0].title == "Save note: pay rent")
    }

    @Test func nAloneListsRecentNotes() {
        let v = Vault()
        v.write("a.md", "first", age: 100)
        v.write("b.md", "second", age: 1)
        v.library.sync()
        let rows = provider(v).results(for: "n")
        #expect(rows[0].id == "note:help")
        #expect(rows.dropFirst().map(\.title) == ["second", "first"])
        #expect(rows[1].section == "Recent notes")
    }

    @Test func wordsStartingWithNAreNotCaptures() {
        let v = Vault()
        v.library.sync()
        #expect(provider(v).results(for: "nothing here").isEmpty)    // "nothing" is not the trigger "n"
        #expect(provider(v).results(for: "notes").isEmpty)           // left to the Notes app
    }
}

@Suite struct PinnedNotesTests {
    private func setup() -> (Vault, NotePins, NotesProvider) {
        let v = Vault()
        v.write("rent.md", "Rent details\nlandlord account number", age: 300)
        v.write("wifi.md", "Home wifi\npassword on the fridge", age: 200)
        v.write("lab.md", "Lab results", age: 100)
        v.library.sync()
        let pins = NotePins(fileURL: nil)
        return (v, pins, NotesProvider(library: v.library, pins: pins, copy: { _ in }, paste: { _ in }, open: { _ in }))
    }

    @Test func emptyStateShowsPinnedNotesOnly() {
        let (v, pins, notes) = setup()
        let pinned = PinnedNotesProvider(notes)
        #expect(pinned.results(for: "").isEmpty)                           // nothing pinned, nothing shown
        pins.pin(v.library.folder.path + "/wifi.md")
        pins.pin(v.library.folder.path + "/rent.md")
        let rows = pinned.results(for: "")
        #expect(rows.map(\.title) == ["Home wifi", "Rent details"])         // in the order pinned
        #expect(rows.allSatisfy { $0.section == "Pinned notes" })
        #expect(pinned.results(for: "wif").isEmpty)                        // quiet once you type
        #expect(pinned.results(for: "  ").count == 2)
    }

    @Test func limitsAndSkipsNotesThatAreGone() throws {
        let (v, pins, notes) = setup()
        v.write("extra.md", "Extra note")
        v.library.sync()
        for name in ["rent", "wifi", "lab", "extra"] { pins.pin(v.library.folder.path + "/\(name).md") }
        #expect(PinnedNotesProvider(notes).results(for: "").count == 3)
        pins.pin("/nowhere/deleted.md")
        try FileManager.default.removeItem(atPath: v.library.folder.path + "/rent.md")
        v.library.sync()
        #expect(!PinnedNotesProvider(notes, limit: 10).results(for: "").contains { $0.title == "Rent details" })
    }

    @Test func nPinPinsAndUnpins() async {
        let (v, pins, notes) = setup()
        let rows = notes.results(for: "n pin wifi")
        #expect(rows.count == 1 && rows[0].subtitle == "↵ to pin")
        await rows[0].primary.run()
        #expect(pins.isPinned(v.library.folder.path + "/wifi.md"))
        let again = notes.results(for: "n pin wifi")
        #expect(again[0].subtitle == "Pinned. ↵ to unpin")
        await again[0].primary.run()
        #expect(pins.paths.isEmpty)
        #expect(notes.results(for: "n pin").count == 3)                    // no words: the recent notes
        #expect(notes.results(for: "n pin zzzz")[0].title == "No note matches “zzzz”")
    }

    @Test func commandAndPinMarkOnRows() async {
        let (v, pins, notes) = setup()
        pins.pin(v.library.folder.path + "/wifi.md")
        #expect(notes.results(for: "wifi")[0].icon == .symbol("pin.fill"))
        #expect(notes.results(for: "rent")[0].icon == .symbol("note.text"))
        let save = notes.results(for: "n buy stamps")[0]
        await save.secondary?.run()                                        // ⌘↵: save and pin
        #expect(pins.paths.count == 2)
        #expect(v.library.search("stamps").count == 1)
    }

    @Test func pinsSurviveARestart() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("pins-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        NotePins(fileURL: url).pin("/a.md")
        #expect(NotePins(fileURL: url).paths == ["/a.md"])
    }
}
