import Foundation

/// Exchange rates against one base currency, with the date they were published.
public struct RateTable: Codable, Equatable, Sendable {
    public var base: String
    public var rates: [String: Double]
    /// When the provider last updated the rates (shown to the user).
    public var asOf: Date
    /// When we downloaded them.
    public var fetchedAt: Date
    /// When the provider says its next update is due (nil for older caches).
    public var nextUpdate: Date?
    /// Near-live quotes per 1 USD for `LiveRates.currencies`, when fetched. Kept in memory only, never saved.
    public var live: [String: Double]?
    public var liveFetchedAt: Date?
    public var liveTimes: [String: Date]?

    private enum CodingKeys: String, CodingKey { case base, rates, asOf, fetchedAt, nextUpdate }

    public init(base: String, rates: [String: Double], asOf: Date, fetchedAt: Date, nextUpdate: Date? = nil) {
        self.base = base
        self.rates = rates
        self.asOf = asOf
        self.fetchedAt = fetchedAt
        self.nextUpdate = nextUpdate
    }

    public func rate(_ code: String) -> Double? {
        code == base ? 1 : rates[code]
    }

    /// 1 `from` is how many `to`.
    public func rate(from: String, to: String) -> Double? {
        guard let f = rate(from), let t = rate(to), f > 0 else { return nil }
        return t / f
    }

    public func convert(_ amount: Double, from: String, to: String) -> Double? {
        rate(from: from, to: to).map { amount * $0 }
    }

    /// Parses open.er-api.com's `/v6/latest/<base>` response.
    public static func parse(_ data: Data, now: Date = Date()) -> RateTable? {
        struct Response: Decodable {
            let result: String
            let base_code: String
            let time_last_update_unix: TimeInterval
            let time_next_update_unix: TimeInterval?
            let rates: [String: Double]
        }
        guard let r = try? JSONDecoder().decode(Response.self, from: data), r.result == "success", !r.rates.isEmpty else { return nil }
        return RateTable(base: r.base_code, rates: r.rates,
                         asOf: Date(timeIntervalSince1970: r.time_last_update_unix), fetchedAt: now,
                         nextUpdate: r.time_next_update_unix.map { Date(timeIntervalSince1970: $0) })
    }
}

extension RateTable {
    /// Guards against a bad response (a glitch, or something in the way of the connection): rates must be positive numbers,
    /// and a rate that jumped by more than half overnight is ignored in favor of the one already saved.
    /// Returns nil when nothing usable is left.
    func sanitized(against old: RateTable?) -> RateTable? {
        guard base == (old?.base ?? base) else { return nil }
        var good: [String: Double] = [:]
        for (code, rate) in rates where rate.isFinite && rate > 0 {
            if let previous = old?.rates[code], previous > 0, rate / previous > 1.5 || rate / previous < 0.5 {
                good[code] = previous
            } else {
                good[code] = rate
            }
        }
        guard !good.isEmpty else { return nil }
        return RateTable(base: base, rates: good, asOf: asOf, fetchedAt: fetchedAt, nextUpdate: nextUpdate)
    }
}

public typealias RateFetcher = @Sendable () async throws -> RateTable

public enum ExchangeRateAPI {
    /// Free, no key. Rates are only requested, nothing about the user is sent.
    public static let url = URL(string: "https://open.er-api.com/v6/latest/USD")!

    public static func fetch() async throws -> RateTable {
        var request = URLRequest(url: url)
        request.timeoutInterval = 3
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, _) = try await URLSession.shared.data(for: request)
        guard let table = RateTable.parse(data) else { throw URLError(.cannotParseResponse) }
        return table
    }
}

/// The cached rates: loaded from disk, refreshed when a day old or when the provider has
/// published new ones, never on the main thread.
public final class RateStore: @unchecked Sendable {
    private let lock = NSLock()
    private var cached: RateTable?
    private var inFlight = false
    private var failed = false
    private var liveQuotes: LiveQuotes?
    private var liveFetchedAt: Date?
    private var liveAttemptedAt: Date?
    private var liveInFlight = false
    private let fileURL: URL?
    private let maxAge: TimeInterval

    public init(fileURL: URL?, maxAge: TimeInterval = 24 * 60 * 60) {
        self.fileURL = fileURL
        self.maxAge = maxAge
        if let fileURL, let data = try? Data(contentsOf: fileURL) {
            let decoder = JSONDecoder()
            cached = try? decoder.decode(RateTable.self, from: data)
        }
    }

    /// True when the last refresh attempt failed (offline, timeout). Cleared by the next success.
    public var lastRefreshFailed: Bool {
        lock.lock(); defer { lock.unlock() }
        return failed
    }

    /// The daily rates, with the near-live quotes laid over them when there are any.
    public var table: RateTable? {
        lock.lock(); defer { lock.unlock() }
        guard var table = cached else { return nil }
        if let liveQuotes, let liveFetchedAt {
            table.live = liveQuotes.perUSD
            table.liveFetchedAt = liveFetchedAt
            table.liveTimes = liveQuotes.times
        }
        return table
    }

    /// Fetches near-live quotes when the last set is over 5 minutes old (and waits 2 minutes after a failure).
    /// Called only when you convert between the live currencies. Returns true when new quotes arrived.
    @discardableResult
    public func refreshLiveIfNeeded(now: Date = Date(), fetch: LiveFetcher = { try await LiveRates.fetch() }) async -> Bool {
        let daily: RateTable? = lock.withLock {
            guard cached != nil, !liveInFlight else { return nil }
            if let fetched = liveFetchedAt, now.timeIntervalSince(fetched) < LiveRates.refreshInterval { return nil }
            if let tried = liveAttemptedAt, now.timeIntervalSince(tried) < LiveRates.retryInterval { return nil }
            liveInFlight = true
            liveAttemptedAt = now
            return cached
        }
        guard let daily else { return false }
        let quotes = (try? await fetch()).flatMap { LiveRates.sanitized($0, against: daily) }
        lock.withLock {
            liveInFlight = false
            if let quotes { liveQuotes = quotes; liveFetchedAt = now }
        }
        return quotes != nil
    }

    /// Fetches only when there is nothing cached or it is stale. A failed
    /// fetch (offline, timeout) leaves the old rates in place.
    @discardableResult
    public func refreshIfNeeded(now: Date = Date(), fetch: RateFetcher = { try await ExchangeRateAPI.fetch() }) async -> Bool {
        guard begin(now: now) else { return false }
        let fetched = (try? await fetch())?.sanitized(against: table)
        finish(fetched)

        guard let fetched else { return false }
        if let fileURL, let data = try? JSONEncoder().encode(fetched) {
            PrivateFile.write(data, to: fileURL)
        }
        return true
    }

    /// Stale when over a day old, or when the provider has published a newer set
    /// (checked at most hourly, so a slow provider is not hammered).
    private func isStale(_ table: RateTable, now: Date) -> Bool {
        let age = now.timeIntervalSince(table.fetchedAt)
        if age >= maxAge { return true }
        if let next = table.nextUpdate, now >= next, age >= 3600 { return true }
        return false
    }

    private func begin(now: Date) -> Bool {
        lock.withLock {
            if inFlight { return false }
            if let cached, !isStale(cached, now: now) { return false }
            inFlight = true
            return true
        }
    }

    private func finish(_ fetched: RateTable?) {
        lock.withLock {
            inFlight = false
            failed = fetched == nil
            if let fetched { cached = fetched }
        }
    }
}
