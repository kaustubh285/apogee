import Foundation

/// Near-live quotes for the currencies that matter most here, on top of the daily table.
/// Source: Yahoo Finance's public chart feed (unofficial, no key). Quotes are minutes old, not tick by tick.
public struct LiveQuotes: Equatable, Sendable {
    /// Units of each currency per 1 USD.
    public var perUSD: [String: Double]
    /// When each one was quoted. Some pairs trade less often, so a conversion shows the older of its two.
    public var times: [String: Date]

    public init(perUSD: [String: Double], times: [String: Date]) {
        self.perUSD = perUSD
        self.times = times
    }

    /// Every currency quoted at one time (tests, and a single-time source).
    public init(perUSD: [String: Double], quoteAt: Date) {
        self.init(perUSD: perUSD, times: perUSD.mapValues { _ in quoteAt })
    }
}

public enum LiveRates {
    /// The pairs among these four use live quotes; everything else keeps the daily table.
    public static let currencies: Set<String> = ["USD", "GBP", "INR", "CAD"]

    /// A fetched quote set is used for this long, then the daily table takes over again.
    public static let lifetime: TimeInterval = 30 * 60
    /// How often a refresh may happen while you keep converting, and how soon to retry after a failure.
    public static let refreshInterval: TimeInterval = 5 * 60
    public static let retryInterval: TimeInterval = 2 * 60

    public static func involves(_ from: String, _ to: String) -> Bool {
        currencies.contains(from) && currencies.contains(to)
    }

    /// Parses one chart response: the latest price and when it was quoted.
    static func parse(_ data: Data) -> (price: Double, time: Date)? {
        struct Response: Decodable {
            struct Chart: Decodable {
                struct Result: Decodable {
                    struct Meta: Decodable { let regularMarketPrice: Double?; let regularMarketTime: TimeInterval? }
                    let meta: Meta
                }
                let result: [Result]?
            }
            let chart: Chart
        }
        guard let r = try? JSONDecoder().decode(Response.self, from: data),
              let meta = r.chart.result?.first?.meta,
              let price = meta.regularMarketPrice, price.isFinite, price > 0,
              let time = meta.regularMarketTime else { return nil }
        return (price, Date(timeIntervalSince1970: time))
    }

    /// Keeps only quotes that agree with the daily table to within 10%, so a bad response cannot set a wild rate.
    static func sanitized(_ quotes: LiveQuotes, against daily: RateTable?) -> LiveQuotes? {
        var good: [String: Double] = [:]
        for (code, value) in quotes.perUSD where value.isFinite && value > 0 {
            if let known = daily?.rates[code], known > 0, value / known > 1.1 || value / known < 0.9 { continue }
            good[code] = value
        }
        guard !good.isEmpty else { return nil }
        return LiveQuotes(perUSD: good, times: quotes.times.filter { good[$0.key] != nil })
    }

    public static func fetch() async throws -> LiveQuotes {
        let codes = currencies.subtracting(["USD"]).sorted()
        var results: [String: (price: Double, time: Date)] = [:]
        try await withThrowingTaskGroup(of: (String, (price: Double, time: Date)?).self) { group in
            for code in codes {
                group.addTask {
                    // The symbol is "USD" + code + "=X", for example USDGBP=X: how many GBP one USD buys.
                    guard let url = URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/USD\(code)=X?interval=1d&range=1d") else { return (code, nil) }
                    var request = URLRequest(url: url)
                    request.timeoutInterval = 3
                    request.cachePolicy = .reloadIgnoringLocalCacheData
                    request.setValue("Apogee", forHTTPHeaderField: "User-Agent")   // generic: nothing about you is sent
                    let (data, response) = try await URLSession.shared.data(for: request)
                    guard (response as? HTTPURLResponse)?.statusCode == 200 else { return (code, nil) }
                    return (code, parse(data))
                }
            }
            for try await (code, quote) in group { if let quote { results[code] = quote } }
        }
        guard !results.isEmpty else { throw URLError(.cannotParseResponse) }
        return LiveQuotes(perUSD: results.mapValues(\.price), times: results.mapValues(\.time))
    }
}

public typealias LiveFetcher = @Sendable () async throws -> LiveQuotes

extension RateTable {
    /// True when this pair can use live quotes right now: both currencies are covered, the quotes were fetched
    /// recently, and they are newer than the daily table.
    public func isLive(from: String, to: String, now: Date = Date()) -> Bool {
        guard let live, let fetched = liveFetchedAt, let times = liveTimes,
              now.timeIntervalSince(fetched) < LiveRates.lifetime, LiveRates.involves(from, to) else { return false }
        func covered(_ c: String) -> Bool { c == "USD" || (live[c] != nil && (times[c] ?? .distantPast) > asOf) }
        return covered(from) && covered(to)
    }

    /// When the older of the two currencies' quotes was made (USD has no quote of its own). nil when not live.
    public func liveQuoteTime(from: String, to: String, now: Date = Date()) -> Date? {
        guard isLive(from: from, to: to, now: now), let times = liveTimes else { return nil }
        return [from, to].compactMap { $0 == "USD" ? nil : times[$0] }.min() ?? liveFetchedAt
    }

    /// 1 `from` is how many `to`, from the live quotes. nil when the pair is not live right now.
    public func liveRate(from: String, to: String, now: Date = Date()) -> Double? {
        guard isLive(from: from, to: to, now: now), let live else { return nil }
        func perUSD(_ c: String) -> Double? { c == "USD" ? 1 : live[c] }
        guard let f = perUSD(from), let t = perUSD(to), f > 0 else { return nil }
        return t / f
    }
}
