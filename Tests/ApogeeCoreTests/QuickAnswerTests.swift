import Foundation
import Testing
@testable import ApogeeCore

private func calc(_ s: String) -> Double? { MathParser.evaluate(s)?.value }

@Suite struct MathParserTests {
    @Test func basics() {
        #expect(calc("12*(3+4)") == 84)
        #expect(calc("2^10") == 1024)
        #expect(calc("sqrt(144)") == 12)
        #expect(calc("10/4") == 2.5)          // no integer division surprise
        #expect(calc("1 + 2 * 3") == 7)
        #expect(calc("(1+2)*3") == 9)
    }

    @Test func unaryAndPowerPrecedence() {
        #expect(calc("-2^2") == -4)
        #expect(calc("2^-1") == 0.5)
        #expect(calc("2^3^2") == 512)         // right associative
        #expect(calc("--3+1") == 4)
    }

    @Test func percentages() {
        #expect(calc("20% of 150") == 30)
        #expect(calc("100 + 10%") == 110)
        #expect(calc("100 - 25%") == 75)
        #expect(calc("50%") == 0.5)
        #expect(calc("10 % 3") == 1)          // modulo when an operand follows
    }

    @Test func constantsAndFunctions() {
        #expect(abs(calc("2*pi")! - 2 * Double.pi) < 1e-12)
        #expect(calc("abs(-3)+1") == 4)
        #expect(calc("round(2.6)+0") == 3)
    }

    @Test func thousandsSeparators() {
        #expect(calc("1,000 + 2,500") == 3500)
        #expect(calc("1,234,567 * 2") == 2469134)
    }

    @Test func notACalculation() {
        #expect(MathParser.evaluate("2") == nil)        // a lone number
        #expect(MathParser.evaluate("pi") == nil)       // a lone constant
        #expect(MathParser.evaluate("safari") == nil)
        #expect(MathParser.evaluate("1/0") == nil)
        #expect(MathParser.evaluate("(1+2") == nil)
        #expect(MathParser.evaluate("1+") == nil)
        #expect(MathParser.evaluate("sqrt(-1)") == nil) // NaN
        #expect(MathParser.evaluate("100 usd to gbp") == nil)
        #expect(MathParser.evaluate("") == nil)
    }

    @Test func floatNoiseIsHidden() {
        #expect(NumberFormat.display(0.1 + 0.2) == "0.3")
        #expect(NumberFormat.display(1024) == "1,024")
        #expect(NumberFormat.plain(1_234_567) == "1234567")
    }
}

private final class Clipboard: @unchecked Sendable {
    private let lock = NSLock(); private var value: String?
    var text: String? { get { lock.withLock { value } } set { lock.withLock { value = newValue } } }
}

private let sampleRates = RateTable(
    base: "USD", rates: ["GBP": 0.8, "EUR": 0.9, "INR": 90, "JPY": 150],
    asOf: Date().addingTimeInterval(-3600),     // an hour ago, so the tests do not age into "old rates"
    fetchedAt: Date().addingTimeInterval(-3600))

/// How the card writes the rate date: "Dec 21, 2026".
private var sampleRateDate: String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US")
    f.dateFormat = "MMM d, yyyy"
    return f.string(from: sampleRates.asOf)
}

@MainActor
@Suite struct CurrencyTests {
    private func provider(_ table: RateTable? = sampleRates, clip: Clipboard = Clipboard()) -> CurrencyProvider {
        CurrencyProvider(rates: { table }, settings: { Settings() }, copy: { clip.text = $0 })
    }

    @Test func parsesForms() {
        #expect(CurrencyProvider.parse("100 usd to gbp") == .init(amount: 100, from: "USD", to: "GBP"))
        #expect(CurrencyProvider.parse("50 eur in inr") == .init(amount: 50, from: "EUR", to: "INR"))
        #expect(CurrencyProvider.parse("1,250.5usd->eur") == .init(amount: 1250.5, from: "USD", to: "EUR"))
        #expect(CurrencyProvider.parse("$20 to eur") == .init(amount: 20, from: "USD", to: "EUR"))
        #expect(CurrencyProvider.parse("100 usd") == .init(amount: 100, from: "USD", to: nil))
        #expect(CurrencyProvider.parse("safari") == nil)
        #expect(CurrencyProvider.parse("100 usd to") == nil)
    }

    @Test func convertsThroughBase() {
        let r = provider().results(for: "100 eur to gbp")
        #expect(r.count == 1)
        #expect(r[0].title == "£88.89")     // 100 / 0.9 * 0.8
        #expect(r[0].style == .card)
    }

    @Test func showsRateDate() {
        let r = provider().results(for: "100 usd to gbp")[0]
        #expect(r.footnote == "Rates as of \(sampleRateDate)")
        #expect(r.label == "CURRENCY")
        #expect(r.subtitle == "100 USD  ·  1 USD = 0.8 GBP")
        #expect(r.title == "£80.00")
    }

    @Test func noTargetUsesHomeCurrency() {
        #expect(provider().results(for: "100 usd")[0].title == "£80.00")
        #expect(provider().results(for: "100 gbp").isEmpty)   // already home
    }

    @Test func copiesWhatTheCardShows() {
        let clip = Clipboard()
        provider(clip: clip).results(for: "10000 usd to inr")[0].primary.run()
        #expect(clip.text == "₹900,000.00")
    }

    @Test func offlineSaysSoOnTheCard() {
        let p = CurrencyProvider(rates: { sampleRates }, settings: { Settings() }, isOffline: { true }, copy: { _ in })
        #expect(p.results(for: "100 usd to gbp")[0].footnote == "Cached rates from \(sampleRateDate) · offline")
    }

    @Test func unknownCodeAndOfflineStates() {
        #expect(provider().results(for: "100 usd to xyz").isEmpty)
        let offline = provider(nil).results(for: "100 usd to gbp")
        #expect(offline.first?.title == "No rates yet")
    }

    @Test func parsesProviderJSON() {
        let json = #"{"result":"success","base_code":"USD","time_last_update_unix":1797811351,"time_next_update_unix":1797899421,"rates":{"USD":1,"GBP":0.78}}"#
        let t = RateTable.parse(Data(json.utf8))
        #expect(t?.rate(from: "USD", to: "GBP") == 0.78)
        #expect(t?.nextUpdate == Date(timeIntervalSince1970: 1_797_899_421))
        #expect(RateTable.parse(Data(#"{"result":"error"}"#.utf8)) == nil)
    }
}

@Suite struct RateStoreTests {
    private func tempURL() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("rates-\(UUID()).json") }

    @Test func fetchesOnceThenUsesCacheForADay() async {
        let url = tempURL(); defer { try? FileManager.default.removeItem(at: url) }
        let store = RateStore(fileURL: url)
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        let counter = Counter()
        let fetch: RateFetcher = { counter.bump(); return RateTable(base: "USD", rates: ["GBP": 0.8], asOf: t0, fetchedAt: t0) }

        #expect(await store.refreshIfNeeded(now: t0, fetch: fetch))
        #expect(await store.refreshIfNeeded(now: t0.addingTimeInterval(3600), fetch: fetch) == false)
        #expect(await store.refreshIfNeeded(now: t0.addingTimeInterval(25 * 3600), fetch: fetch))
        #expect(counter.value == 2)
        #expect(!store.lastRefreshFailed)
    }

    @Test func refreshesEarlyWhenProviderPublishedNewRates() async {
        let store = RateStore(fileURL: nil)
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        let next = t0.addingTimeInterval(6 * 3600)
        let fetch: RateFetcher = { RateTable(base: "USD", rates: ["GBP": 0.8], asOf: t0, fetchedAt: t0, nextUpdate: next) }
        _ = await store.refreshIfNeeded(now: t0, fetch: fetch)
        #expect(await store.refreshIfNeeded(now: t0.addingTimeInterval(5 * 3600), fetch: fetch) == false)  // not due yet
        #expect(await store.refreshIfNeeded(now: next.addingTimeInterval(60), fetch: fetch))             // due, and over an hour old
    }

    @Test func survivesRestartAndOfflineFailure() async {
        let url = tempURL(); defer { try? FileManager.default.removeItem(at: url) }
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        _ = await RateStore(fileURL: url).refreshIfNeeded(now: t0) {
            RateTable(base: "USD", rates: ["GBP": 0.8], asOf: t0, fetchedAt: t0)
        }
        let reopened = RateStore(fileURL: url)
        #expect(reopened.table?.rate("GBP") == 0.8)
        let ok = await reopened.refreshIfNeeded(now: t0.addingTimeInterval(48 * 3600)) { throw URLError(.notConnectedToInternet) }
        #expect(ok == false)
        #expect(reopened.lastRefreshFailed)              // so the card can say "offline"
        #expect(reopened.table?.rate("GBP") == 0.8)   // old rates kept
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock(); private var n = 0
    func bump() { lock.withLock { n += 1 } }
    var value: Int { lock.withLock { n } }
}

@MainActor
@Suite struct TimeTests {
    // Dec 21, 2026 12:00 UTC (winter: London = UTC, Tokyo = +9, New York = -5)
    private let noon = Date(timeIntervalSince1970: 1_797_854_400)
    private func provider(_ settings: Settings = Settings(), now: Date? = nil, clip: Clipboard = Clipboard()) -> TimeProvider {
        let n = now ?? noon
        return TimeProvider(settings: { settings }, now: { n }, copy: { clip.text = $0 })
    }

    @Test func parsesForms() {
        #expect(TimeProvider.parse("time tokyo") == ["tokyo"])
        #expect(TimeProvider.parse("time in new york") == ["new york"])
        #expect(TimeProvider.parse("time tokyo, sf") == ["tokyo", "sf"])
        #expect(TimeProvider.parse("time") == [])
        #expect(TimeProvider.parse("timer") == nil)
        #expect(TimeProvider.parse("tokyo") == nil)
    }

    @Test func tokyoFromLondon() {
        let r = provider().results(for: "time tokyo")[0]
        #expect(r.title == "9:00 PM")
        #expect(r.label == "TIME · TOKYO")
        #expect(r.subtitle == "+9 h from London  ·  today")
        #expect(r.footnote == "Mon, Dec 21, 12:00 PM for you")
        #expect(r.style == .card)
    }

    @Test func dayOffsetAndBehind() {
        let late = noon.addingTimeInterval(8 * 3600) // 20:00 UTC
        #expect(provider(now: late).results(for: "time tokyo")[0].subtitle?.contains("tomorrow") == true)
        #expect(provider().results(for: "time new york")[0].subtitle?.hasPrefix("−5 h from London") == true)
    }

    @Test func halfHourZones() {
        let r = provider().results(for: "time mumbai")[0]
        #expect(r.title == "5:30 PM")
        #expect(r.subtitle?.hasPrefix("+5 h 30 m from London") == true)
    }

    @Test func daylightSavingIsAutomatic() {
        let summer = Date(timeIntervalSince1970: 1_783_944_000) // Jul 13, 2026 12:00 UTC
        #expect(provider(now: summer).results(for: "time new york")[0].title == "8:00 AM") // -4 in summer
        #expect(provider(now: summer).results(for: "time london")[0].title == "1:00 PM")  // BST
    }

    @Test func multipleCitiesAreRows() {
        let r = provider().results(for: "time tokyo, sf")
        #expect(r.count == 2)
        #expect(r.allSatisfy { $0.style == .row })
        #expect(r[1].title == "4:00 AM")
        #expect(r[0].subtitle == "Tokyo · Today, Mon, Dec 21 · +9 h from London")
    }

    @Test func aliasesAndPrefixes() {
        let resolver = CityResolver(userAliases: ["work": "Asia/Singapore"])
        #expect(resolver.city(for: "NYC")?.identifier == "America/New_York")
        #expect(resolver.city(for: "new y")?.identifier == "America/New_York")
        #expect(resolver.city(for: "work")?.identifier == "Asia/Singapore")
        #expect(resolver.city(for: "buenos aires")?.identifier == "America/Argentina/Buenos_Aires")
        #expect(resolver.city(for: "nowhereville") == nil)
    }

    @Test func plainTimeShowsHomeAndCopyUsesClock() {
        let clip = Clipboard()
        let r = provider(clip: clip).results(for: "time")[0]
        #expect(r.title == "12:00 PM")
        r.primary.run()
        #expect(clip.text == "12:00 PM")
    }

    @Test func unknownCityGivesNothing() {
        #expect(provider().results(for: "time atlantis").isEmpty)
    }
}

@Suite struct SettingsTests {
    @Test func missingKeysFallBackAndFileIsCreated() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("s-\(UUID())/settings.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = SettingsStore(fileURL: url)
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(store.current.homeCurrency == "GBP")

        try Data(#"{"homeCurrency":"usd"}"#.utf8).write(to: url)
        store.reload()
        #expect(store.current.homeCurrency == "USD")
        #expect(store.current.homeTimeZone == "Europe/London")

        try Data("not json".utf8).write(to: url)
        store.reload()
        #expect(store.current.homeCurrency == "USD")   // keeps last good value
    }
}
