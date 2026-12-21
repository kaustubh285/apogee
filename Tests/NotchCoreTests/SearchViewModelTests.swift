import Testing
@testable import NotchCore

private struct Fixed: SearchProvider {
    let items: [(String, String)]
    func results(for query: String) -> [SearchResult] {
        query.isEmpty ? [] : items.map { id, title in
            SearchResult(id: id, title: title, icon: .symbol("circle"), primary: SearchAction("↵") {})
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
}
