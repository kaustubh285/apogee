import Foundation
import Testing
@testable import NotchCore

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
        #expect(unit("90 min") == nil)                        // time and data need an explicit target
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
        #expect(DateProvider.parseDate("12/25") == .init(year: nil, month: 12, day: 25))
        #expect(DateProvider.parseDate("1/2/27") == .init(year: 2027, month: 1, day: 2))
        #expect(DateProvider.parseDate("2027-03-04") == .init(year: 2027, month: 3, day: 4))
        #expect(DateProvider.parseDate("banana 5") == nil)
        #expect(DateProvider.parseDate("13/40") == nil)
    }

    @Test func daysUntil() {
        #expect(date("days until dec 25")?.title == "4 days")
        #expect(date("days until dec 25")?.subtitle == "until Fri, Dec 25, 2026")
        #expect(date("days until dec 21")?.title == "Today")
        #expect(date("days until jan 1")?.title == "11 days")        // rolls to next year
        #expect(date("days until tomorrow")?.title == "1 day")
        #expect(date("days until 2027-12-21")?.title == "365 days")
        #expect(date("days until feb 30") == nil)
    }

    @Test func daysSince() {
        #expect(date("days since dec 1")?.title == "20 days")
        #expect(date("days since dec 25")?.title == "361 days")      // last year's, since this year's is ahead
        #expect(date("days since 2026-01-01")?.title == "354 days")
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
