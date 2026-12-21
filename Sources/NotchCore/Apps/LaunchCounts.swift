import Foundation

/// How many times each app was launched from the launcher. Counts only, never what
/// was typed. Stored as plain JSON.
public final class LaunchCounts: @unchecked Sendable {
    private let lock = NSLock()
    private var counts: [String: Int]
    private let fileURL: URL?

    /// Pass nil for an in-memory store (tests).
    public init(fileURL: URL?) {
        self.fileURL = fileURL
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([String: Int].self, from: data) {
            counts = decoded
        } else {
            counts = [:]
        }
    }

    public func count(for id: String) -> Int {
        lock.lock(); defer { lock.unlock() }
        return counts[id, default: 0]
    }

    public func record(_ id: String) {
        lock.lock()
        counts[id, default: 0] += 1
        let snapshot = counts
        lock.unlock()
        guard let fileURL, let data = try? JSONEncoder().encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
