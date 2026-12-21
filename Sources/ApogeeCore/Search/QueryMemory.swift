import Foundation

/// The launcher's short memory: the last query, kept for a little while so closing the panel
/// to copy something and reopening it lands you back where you were. Held in memory only,
/// never written to disk, and gone when the window passes or the app quits.
public struct QueryMemory: Sendable {
    private var query: String?
    private var savedAt = Date.distantPast

    public init() {}

    public mutating func remember(_ query: String, at date: Date = Date()) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        self.query = trimmed.isEmpty ? nil : query
        savedAt = date
    }

    public mutating func forget() { query = nil }

    /// The remembered query if it is younger than `window` seconds.
    public func recall(at date: Date = Date(), within window: TimeInterval) -> String? {
        guard window > 0, let query, date.timeIntervalSince(savedAt) <= window else { return nil }
        return query
    }
}
