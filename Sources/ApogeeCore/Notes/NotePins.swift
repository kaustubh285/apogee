import Foundation

/// Which notes are pinned, as a plain JSON list of file paths (`pinned-notes.json`). Pinned notes lead the
/// launcher's empty state. The order is the order you pinned them in.
public final class NotePins: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [String] = []
    private let fileURL: URL?

    /// nil keeps the pins in memory (tests).
    public init(fileURL: URL?) {
        self.fileURL = fileURL
        if let fileURL, let data = try? Data(contentsOf: fileURL), let paths = try? JSONDecoder().decode([String].self, from: data) {
            list = paths
        }
    }

    public var paths: [String] { lock.withLock { list } }

    public func isPinned(_ path: String) -> Bool { lock.withLock { list.contains(path) } }

    public func pin(_ path: String) {
        lock.withLock { if !list.contains(path) { list.append(path) } }
        save()
    }

    public func unpin(_ path: String) {
        lock.withLock { list.removeAll { $0 == path } }
        save()
    }

    private func save() {
        guard let fileURL else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        if let data = try? encoder.encode(paths) { PrivateFile.write(data, to: fileURL) }
    }
}
