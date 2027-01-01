import Foundation
import Testing
@testable import ApogeeCore

private final class Tally: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func bump() { lock.withLock { n += 1 } }
    var value: Int { lock.withLock { n } }
}

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

/// A daily table published at t0 - 11 hours, as it would be mid-morning.
private func daily() -> RateTable {
    RateTable(base: "USD", rates: ["GBP": 0.78, "INR": 93.6, "CAD": 1.44, "EUR": 0.85],
              asOf: t0.addingTimeInterval(-11 * 3600), fetchedAt: t0.addingTimeInterval(-10 * 3600))
}

private func quotes(gbp: Double = 0.7861, at: Date? = nil) -> LiveQuotes {
    LiveQuotes(perUSD: ["GBP": gbp, "INR": 93.675, "CAD": 1.4425], quoteAt: at ?? t0.addingTimeInterval(-120))
}

@Suite("Live rates")
struct LiveRatesTests {
    @Test func parsesAChartResponse() {
        let json = #"{"chart":{"result":[{"meta":{"currency":"GBP","symbol":"USDGBP=X","regularMarketPrice":0.7861,"regularMarketTime":1798642246}}],"error":null}}"#
        let q = LiveRates.parse(Data(json.utf8))
        #expect(q?.price == 0.7861)
        #expect(q?.time == Date(timeIntervalSince1970: 1_798_642_246))
        #expect(LiveRates.parse(Data(#"{"chart":{"result":null,"error":{"code":"Not Found"}}}"#.utf8)) == nil)
        #expect(LiveRates.parse(Data(#"{"chart":{"result":[{"meta":{"regularMarketPrice":-1,"regularMarketTime":1}}]}}"#.utf8)) == nil)
        #expect(LiveRates.parse(Data("<html>blocked</html>".utf8)) == nil)
    }

    @Test func dropsQuotesThatDisagreeWithTheDailyTable() {
        let wild = LiveQuotes(perUSD: ["GBP": 0.50, "INR": 93.7, "CAD": 1.44], quoteAt: t0)   // GBP 36% off
        let clean = LiveRates.sanitized(wild, against: daily())
        #expect(clean?.perUSD["GBP"] == nil)
        #expect(clean?.perUSD["INR"] == 93.7)
        #expect(LiveRates.sanitized(LiveQuotes(perUSD: ["GBP": 9], quoteAt: t0), against: daily()) == nil)
    }

    @Test func onlyTheFourCurrenciesAreLive() {
        #expect(LiveRates.involves("GBP", "INR"))
        #expect(LiveRates.involves("USD", "CAD"))
        #expect(!LiveRates.involves("USD", "EUR"))
        #expect(!LiveRates.involves("JPY", "GBP"))
    }

    @Test func liveRateIsUsedWhileFreshAndNewerThanTheDailyTable() {
        var table = daily()
        table.live = quotes().perUSD
        table.liveFetchedAt = t0.addingTimeInterval(-60)
        table.liveTimes = quotes().times
        #expect(table.isLive(from: "GBP", to: "INR", now: t0))
        // GBP to INR through USD: 93.675 / 0.7861
        #expect(abs((table.liveRate(from: "GBP", to: "INR", now: t0) ?? 0) - 93.675 / 0.7861) < 1e-9)
        #expect(table.liveRate(from: "USD", to: "GBP", now: t0) == 0.7861)
        #expect(table.liveRate(from: "USD", to: "EUR", now: t0) == nil)                      // EUR is daily only
        #expect(table.liveRate(from: "GBP", to: "INR", now: t0.addingTimeInterval(31 * 60)) == nil)   // fetched too long ago
        table.liveTimes = ["GBP": table.asOf.addingTimeInterval(-1), "INR": t0, "CAD": t0]    // weekend: GBP quote older than the daily table
        #expect(table.liveRate(from: "GBP", to: "INR", now: t0) == nil)
        #expect(table.liveRate(from: "USD", to: "INR", now: t0) != nil)                      // the other pairs are still fresh
    }

    @Test func liveQuotesAreNeverWrittenToDisk() throws {
        var table = daily()
        table.live = quotes().perUSD
        table.liveFetchedAt = t0
        table.liveTimes = quotes().times
        let json = String(decoding: try JSONEncoder().encode(table), as: UTF8.self)
        #expect(!json.contains("live"))
        // Old rates.json files (without the live fields) still load.
        #expect((try? JSONDecoder().decode(RateTable.self, from: JSONEncoder().encode(daily()))) != nil)
    }
}

@Suite("Live rate refresh")
struct LiveRefreshTests {
    private func store() async -> RateStore {
        let s = RateStore(fileURL: nil)
        _ = await s.refreshIfNeeded(now: t0) { daily() }
        return s
    }

    @Test func needsDailyRatesFirstThenOverlaysLiveOnes() async {
        let empty = RateStore(fileURL: nil)
        #expect(await empty.refreshLiveIfNeeded(now: t0) { quotes() } == false)

        let s = await store()
        #expect(s.table?.live == nil)
        #expect(await s.refreshLiveIfNeeded(now: t0) { quotes() })
        #expect(s.table?.live?["GBP"] == 0.7861)
        #expect(s.table?.rates["GBP"] == 0.78)   // the daily rate underneath is untouched
    }

    @Test func refreshesAtMostEveryFiveMinutes() async {
        let s = await store()
        let calls = Tally()
        let fetch: LiveFetcher = { calls.bump(); return quotes() }
        #expect(await s.refreshLiveIfNeeded(now: t0, fetch: fetch))
        #expect(await s.refreshLiveIfNeeded(now: t0.addingTimeInterval(200), fetch: fetch) == false)
        #expect(await s.refreshLiveIfNeeded(now: t0.addingTimeInterval(301), fetch: fetch))
        #expect(calls.value == 2)
    }

    @Test func aFailureWaitsTwoMinutesAndKeepsTheDailyRates() async {
        let s = await store()
        let calls = Tally()
        let failing: LiveFetcher = { calls.bump(); throw URLError(.notConnectedToInternet) }
        #expect(await s.refreshLiveIfNeeded(now: t0, fetch: failing) == false)
        #expect(await s.refreshLiveIfNeeded(now: t0.addingTimeInterval(60), fetch: failing) == false)
        #expect(calls.value == 1)
        #expect(await s.refreshLiveIfNeeded(now: t0.addingTimeInterval(121), fetch: failing) == false)
        #expect(calls.value == 2)
        #expect(s.table?.live == nil)
        #expect(s.table?.rates["GBP"] == 0.78)
    }

    @Test func aWildQuoteIsRejected() async {
        let s = await store()
        #expect(await s.refreshLiveIfNeeded(now: t0) { LiveQuotes(perUSD: ["GBP": 5], quoteAt: t0) } == false)
        #expect(s.table?.live == nil)
    }
}

@Suite("Live currency card")
struct LiveCurrencyCardTests {
    private func table(live: Bool) -> RateTable {
        var t = daily()
        if live {
            t.live = quotes().perUSD
            t.liveFetchedAt = t0.addingTimeInterval(-60)
            // INR trades less often than GBP: a conversion shows the older of its two quotes.
            t.liveTimes = ["GBP": t0.addingTimeInterval(-30), "INR": t0.addingTimeInterval(-40 * 60), "CAD": t0.addingTimeInterval(-90)]
        }
        return t
    }

    private func provider(_ table: RateTable, settings: Settings = Settings(), refresh: @escaping @Sendable () -> Void = {}) -> CurrencyProvider {
        CurrencyProvider(rates: { table }, settings: { settings }, liveRefresh: refresh, now: { t0 }, copy: { _ in })
    }

    @Test func usesTheLiveRateAndSaysHowOldItIs() {
        let r = provider(table(live: true)).results(for: "100 usd to gbp")[0]
        #expect(r.title == "£78.61")
        #expect(r.footnote == "Live rate · just now")
    }

    @Test func crossPairsBetweenTheFourAreLiveToo() {
        let r = provider(table(live: true)).results(for: "10 gbp to inr")[0]
        #expect(r.footnote == "Live rate · 40 min ago")
        #expect(r.title == "₹1,191.64")   // 10 * 93.675 / 0.7861
    }

    @Test func otherCurrenciesKeepTheDailyRate() {
        let r = provider(table(live: true)).results(for: "100 usd to eur")[0]
        #expect(r.title == "€85.00")
        #expect(r.footnote?.hasPrefix("Rates as of") == true)
    }

    @Test func fallsBackToDailyWithoutLiveQuotes() {
        let r = provider(table(live: false)).results(for: "100 usd to gbp")[0]
        #expect(r.title == "£78.00")
        #expect(r.footnote?.hasPrefix("Rates as of") == true)
    }

    @Test func askForFreshQuotesOnlyForTheLivePairs() {
        let calls = Tally()
        let p = provider(table(live: false)) { calls.bump() }
        _ = p.results(for: "100 usd to eur")
        #expect(calls.value == 0)
        _ = p.results(for: "100 usd to gbp")
        #expect(calls.value == 1)
    }

    @Test func settingsSwitchItOff() {
        var off = Settings(); off.liveRates = false
        let calls = Tally()
        let r = provider(table(live: true), settings: off) { calls.bump() }.results(for: "100 usd to gbp")[0]
        #expect(r.title == "£78.00")
        #expect(calls.value == 0)

        var noDownloads = Settings(); noDownloads.downloadRates = false
        _ = provider(table(live: true), settings: noDownloads) { calls.bump() }.results(for: "100 usd to gbp")
        #expect(calls.value == 0)
    }
}
