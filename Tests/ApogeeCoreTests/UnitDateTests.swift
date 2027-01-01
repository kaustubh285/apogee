import Foundation
import Testing
@testable import ApogeeCore

private func unit(_ q: String) -> SearchResult? { UnitProvider(copy: { _ in }).results(for: q).first }

@Suite struct UnitTests {
    @Test func lengthAndDefaults() {
        #expect(unit("5 km in miles")?.title == "3.1069 mi")
        #expect(unit("5 km")?.title == "3.1069 mi")          // no target: the matching US unit
        #expect(unit("6 ft to cm")?.title == "182.88 cm")
        #expect(unit("1 in to cm")?.title == "2.54 cm")      // "in" as a unit and as a connector
        #expect(unit("10 cm in in")?.title == "3.937 in")
    }

    @Test func massVolumeSpeed() {
        #expect(unit("10 lb to kg")?.title == "4.5359 kg")
        #expect(unit("1 gal to l")?.title == "3.7854 L")
        #expect(unit("60 mph to kph")?.title == "96.5606 km/h")
        #expect(unit("2 cups in ml")?.title == "473.1765 mL")
    }

    @Test func temperature() {
        #expect(unit("72 f to c")?.title == "22.2222°C")
        #expect(unit("100c")?.title == "212°F")
        #expect(unit("0 c to k")?.title == "273.15 K")
        #expect(unit("-40 f to c")?.title == "-40°C")
    }

    @Test func dataAndTime() {
        #expect(unit("1 gb to mb")?.title == "1,000 MB")
        #expect(unit("1 gib to mib")?.title == "1,024 MiB")
        #expect(unit("90 min to h")?.title == "1.5 h")
        #expect(unit("1 gb") == nil)                          // data still needs an explicit target
    }

    @Test func secondsAndMilliseconds() {
        #expect(unit("1500 ms to s")?.title == "1.5 s")
        #expect(unit("2 s to ms")?.title == "2,000 ms")
        #expect(unit("90 seconds to min")?.title == "1.5 min")
        #expect(unit("250 milliseconds to s")?.title == "0.25 s")
        #expect(unit("3 min to ms")?.title == "180,000 ms")
        #expect(unit("1 h to s")?.title == "3,600 s")
        #expect(unit("5000 µs to ms")?.title == "5 ms")
        #expect(unit("5000 us to ms")?.title == "5 ms")
        #expect(unit("1 ms to ns")?.title == "1,000,000 ns")
        #expect(unit("0.5 s to µs")?.title == "500,000 µs")
    }

    @Test func timeWithoutATargetGoesToTheNextSensibleUnit() {
        #expect(unit("500 ms")?.title == "0.5 s")
        #expect(unit("90 s")?.title == "1.5 min")
        #expect(unit("90 min")?.title == "5,400 s")
        #expect(unit("2 h")?.title == "120 min")
        #expect(unit("3 d")?.title == "72 h")
        #expect(unit("2 wk")?.title == "14 d")
    }

    @Test func refusesMismatchesAndCurrencies() {
        #expect(unit("5 km to kg") == nil)
        #expect(unit("100 usd to gbp") == nil)
        #expect(unit("hello") == nil)
        #expect(unit("5 km to km") == nil)
    }

    @Test func copiesTheAnswerAndSurvivesTheQuery() async {
        final class Box: @unchecked Sendable { var text: String? }
        let box = Box()
        let r = UnitProvider(copy: { box.text = $0 }).results(for: "5 km")[0]
        await r.primary.run()
        #expect(box.text == "3.1069 mi")
        #expect(r.primary.keepsQuery)
    }
}

@Suite struct DateTests {
    // Monday, December 21, 2026, noon in a fixed time zone so the tests do not depend on the machine.
    private static var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }()
    private static let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 12))!

    private func date(_ q: String) -> SearchResult? {
        DateProvider(calendar: Self.calendar, now: { Self.now }, copy: { _ in }).results(for: q).first
    }

    @Test func parsesWrittenDates() {
        #expect(DateProvider.parseDate("dec 25") == .init(year: nil, month: 12, day: 25))
        #expect(DateProvider.parseDate("December 25th, 2027") == .init(year: 2027, month: 12, day: 25))
        #expect(DateProvider.parseDate("25 dec") == .init(year: nil, month: 12, day: 25))
        #expect(DateProvider.parseDate("12/25") == nil)
        #expect(DateProvider.parseDate("12/25/2026") == .init(year: 2026, month: 12, day: 25))
        #expect(DateProvider.parseDate("1/2/27") == .init(year: 2027, month: 1, day: 2))
        #expect(DateProvider.parseDate("2027-03-04") == .init(year: 2027, month: 3, day: 4))
        #expect(DateProvider.parseDate("banana 5") == nil)
        #expect(DateProvider.parseDate("13/40") == nil)
    }

    @Test func bareDateShowsDaysAway() {
        #expect(date("dec 25")?.title == "4 days")
        #expect(date("dec 25")?.subtitle == "until Fri, Dec 25, 2026")
        #expect(date("dec 21")?.title == "Today")
        #expect(date("jan 1")?.title == "11 days")                 // no year: rolls to the next one
        #expect(date("jan 1 2026")?.title == "354 days ago")
        #expect(date("jan 1 2026")?.subtitle == "Thu, Jan 1, 2026")
        #expect(date("2027-12-21")?.title == "365 days")
        #expect(date("dec 22 2026")?.title == "1 day")
        #expect(date("feb 30") == nil)
        #expect(date("12/25") == nil)                               // the calculator's division
    }

    @Test func offsets() {
        #expect(date("in 3 weeks")?.title == "Mon, Jan 11, 2027")
        #expect(date("in 3 weeks")?.subtitle == "in 3 weeks")
        #expect(date("10 days from now")?.title == "Thu, Dec 31, 2026")
        #expect(date("2 months ago")?.title == "Wed, Oct 21, 2026")
        #expect(date("1 year ago")?.subtitle == "1 year ago")
        #expect(date("in a while") == nil)
    }
}

private final class Opened: @unchecked Sendable {
    private let lock = NSLock(); private var urls: [URL] = []; private var store: [String: String] = [:]
    func open(_ u: URL) { lock.withLock { urls.append(u) } }
    var last: URL? { lock.withLock { urls.last } }
    func add(_ k: String, _ v: String) { lock.withLock { store[k] = v } }
    var added: [String: String] { lock.withLock { store } }
}

@Suite struct LinksTests {
    private func provider(_ box: Opened = Opened()) -> LinksProvider {
        LinksProvider(links: { LinksProvider.starter }, open: { box.open($0) }, copy: { _ in }, editFile: {},
                      add: { box.add($0, $1) })
    }

    @Test func exactTriggerOpens() async {
        let box = Opened()
        let rows = provider(box).results(for: "gh")
        #expect(rows.count == 1)
        #expect(rows[0].title == "Open github.com")
        await rows[0].primary.run()
        #expect(box.last?.absoluteString == "https://github.com")
        #expect(provider().results(for: "githu").isEmpty)           // exact, never prefix
    }

    @Test func searchTemplatesTakeTheRestOfTheQuery() async {
        let box = Opened()
        let rows = provider(box).results(for: "yt lofi beats & chill")
        #expect(rows[0].title == "Search youtube.com for “lofi beats & chill”")
        await rows[0].primary.run()
        #expect(box.last?.absoluteString == "https://www.youtube.com/results?search_query=lofi%20beats%20%26%20chill")
        #expect(provider().results(for: "gh")[0].subtitle == "Quicklink · gh")
    }

    @Test func addNormalizesAndValidates() async {
        let box = Opened()
        let ok = provider(box).results(for: "link add docs developer.apple.com")
        #expect(ok[0].title == "Add quicklink “docs”")
        #expect(ok[0].subtitle == "https://developer.apple.com")
        await ok[0].primary.run()
        #expect(box.added["docs"] == "https://developer.apple.com")
        #expect(provider().results(for: "link add x javascript:alert(1)")[0].title == "That is not a web address")
        #expect(provider().results(for: "link add x not a url")[0].title == "That is not a web address")
        #expect(provider().results(for: "link add gh")[0].title.hasPrefix("Add quicklink"))
    }

    @Test func listsAndRemoves() {
        let list = provider().results(for: "link")
        #expect(list[0].id == "link:edit")
        #expect(list.count == 1 + LinksProvider.starter.count)
        #expect(provider().results(for: "link remove ca")[0].title == "Remove quicklink “cal”")
    }
}
