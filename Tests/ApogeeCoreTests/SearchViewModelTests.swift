import Foundation
import Testing
@testable import ApogeeCore

private struct Fixed: SearchProvider {
    let items: [(String, String)]
    func results(for query: String) -> [SearchResult] {
        query.isEmpty ? [] : items.map { id, title in
            SearchResult(id: id, title: title, icon: .symbol("circle"), primary: SearchAction("Open") {})
        }
    }
}

@MainActor
@Suite struct SearchViewModelTests {
    @Test func emptyQueryYieldsNoResultsFromQueryProviders() {
        let vm = SearchViewModel(providers: [EchoProvider()])
        #expect(vm.results.isEmpty)
    }

    @Test func mergesInProviderOrderAndDedupesById() {
        let a = Fixed(items: [("1", "first"), ("2", "second")])
        let b = Fixed(items: [("2", "dup"), ("3", "third")])
        let vm = SearchViewModel(providers: [a, b])
        vm.query = "x"
        #expect(vm.results.map(\.title) == ["first", "second", "third"])
    }

    @Test func capsResults() {
        let items = (0..<20).map { ("\($0)", "r\($0)") }
        let vm = SearchViewModel(providers: [Fixed(items: items)], maxResults: 8)
        vm.query = "x"
        #expect(vm.results.count == 8)
    }

    @Test func selectionWrapsAndResetsOnQueryChange() {
        let vm = SearchViewModel(providers: [Fixed(items: [("1", "a"), ("2", "b"), ("3", "c")])])
        vm.query = "x"
        vm.moveUp()
        #expect(vm.selection == 2)
        vm.moveDown()
        #expect(vm.selection == 0)
        vm.moveDown()
        vm.query = "xy"
        #expect(vm.selection == 0)
    }

    @Test func runningDismissesBeforeActing() {
        var order: [String] = []
        let vm = SearchViewModel(providers: [EchoProvider()])
        vm.query = "hi"
        vm.onDismiss = { order.append("dismiss") }
        vm.runPrimary()
        order.append("done")
        #expect(order == ["dismiss", "done"])
    }

    @Test func secondaryIsNoOpWhenAbsent() {
        var dismissed = false
        let vm = SearchViewModel(providers: [EchoProvider()])
        vm.query = "hi"
        vm.onDismiss = { dismissed = true }
        vm.runSecondary()
        #expect(!dismissed)
    }

    @Test func resetClearsQuery() {
        let vm = SearchViewModel(providers: [EchoProvider()])
        vm.query = "hi"
        vm.reset()
        #expect(vm.query.isEmpty && vm.results.isEmpty)
    }

    @Test func fallbackOnlyShowsWhenNothingElseMatched() {
        let web = FixedStyle(id: "web", style: .fallback)
        let hit = FixedStyle(id: "hit", style: .row)
        let none = SearchViewModel(providers: [FixedStyle(id: "none", style: .row, empty: true), web])
        none.query = "zzq"
        #expect(none.results.map(\.id) == ["web"])
        #expect(none.hasNoMatches)

        let some = SearchViewModel(providers: [hit, web])
        some.query = "x"
        #expect(some.results.map(\.id) == ["hit"])
        #expect(!some.hasNoMatches)
    }

    @Test func confirmationKeepsPanelOpenThenDismisses() async throws {
        let vm = SearchViewModel(providers: [Confirming()])
        vm.confirmationDelay = 0.02
        vm.query = "x"
        var dismissed = false
        var ran = false
        Confirming.onRun = { ran = true }
        vm.onDismiss = { dismissed = true }
        vm.runPrimary()
        #expect(ran)                       // acts immediately
        #expect(vm.confirmation == "Copied x")
        #expect(!dismissed)                // but stays open
        #expect(vm.footerKeys == [.init("✓", "Copied x")])
        vm.runPrimary()                    // ignored while confirming
        try await Task.sleep(for: .milliseconds(120))
        #expect(dismissed)
    }

    @Test func footerKeysFollowTheSelection() {
        let vm = SearchViewModel(providers: [EchoProvider()])
        #expect(vm.footerKeys == [.init("esc", "Close")])
        vm.query = "hi"
        #expect(vm.footerKeys == [.init("↵", "Copy"), .init("esc", "Close")])
    }
}

private struct FixedStyle: SearchProvider {
    let id: String
    let style: SearchResult.Style
    var empty = false
    func results(for query: String) -> [SearchResult] {
        if empty || query.isEmpty { return [] }
        return [SearchResult(id: id, title: id, icon: .symbol("circle"), primary: SearchAction("Go") {}, style: style)]
    }
}

private struct Confirming: SearchProvider {
    nonisolated(unsafe) static var onRun: () -> Void = {}
    func results(for query: String) -> [SearchResult] {
        query.isEmpty ? [] : [SearchResult(id: "c", title: query, icon: .symbol("circle"),
            primary: SearchAction("Copy", confirmation: "Copied \(query)") { Confirming.onRun() })]
    }
}

@Suite struct QueryMemoryTests {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    @Test func recallsWithinTheWindowOnly() {
        var memory = QueryMemory()
        memory.remember("30 * 2", at: t0)
        #expect(memory.recall(at: t0.addingTimeInterval(60), within: 90) == "30 * 2")
        #expect(memory.recall(at: t0.addingTimeInterval(91), within: 90) == nil)
    }

    @Test func zeroWindowDisablesIt() {
        var memory = QueryMemory()
        memory.remember("x", at: t0)
        #expect(memory.recall(at: t0, within: 0) == nil)
    }

    @Test func blankIsNotRemembered() {
        var memory = QueryMemory()
        memory.remember("   ", at: t0)
        #expect(memory.recall(at: t0, within: 90) == nil)
    }

    @Test func forgetClears() {
        var memory = QueryMemory()
        memory.remember("x", at: t0)
        memory.forget()
        #expect(memory.recall(at: t0, within: 90) == nil)
    }
}

@MainActor
@Suite struct QuerySurvivalTests {
    @Test func dismissingWithoutRunningKeepsTheQuery() {
        let vm = SearchViewModel(providers: [EchoProvider()])
        vm.query = "hi"
        #expect(vm.queryShouldSurvive)
    }

    @Test func finishingActionsDropItAndCopiesKeepIt() {
        let finishing = SearchViewModel(providers: [EchoProvider()])   // plain action
        finishing.query = "hi"
        finishing.runPrimary()
        #expect(!finishing.queryShouldSurvive)

        let copying = SearchViewModel(providers: [KeepProvider()])
        copying.confirmationDelay = 5
        copying.query = "x"
        copying.runPrimary()
        #expect(copying.queryShouldSurvive)
        copying.reset()
        #expect(copying.queryShouldSurvive)   // reset starts a new session
    }
}

private struct KeepProvider: SearchProvider {
    func results(for query: String) -> [SearchResult] {
        query.isEmpty ? [] : [SearchResult(id: "k", title: query, icon: .symbol("circle"),
            primary: SearchAction("Copy", confirmation: "Copied", keepsQuery: true) {})]
    }
}
