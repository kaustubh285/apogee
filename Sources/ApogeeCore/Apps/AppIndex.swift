import Foundation

/// Finds installed apps. Top level of each folder only, so nested helper apps
/// (inside other bundles) never show up. Deduped by bundle id, first folder wins.
public enum AppScanner {
    public static var defaultRoots: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/Applications/Utilities"),
            URL(fileURLWithPath: "/System/Applications"),
            URL(fileURLWithPath: "/System/Applications/Utilities"),
            URL(fileURLWithPath: "/System/Library/CoreServices/Applications"),
            // Safari lives here on recent macOS; /Applications/Safari.app is a hidden symlink to it.
            URL(fileURLWithPath: "/System/Cryptexes/App/System/Applications"),
            home.appendingPathComponent("Applications"),
        ]
    }

    /// Finder is not in any Applications folder but is the one system app people launch.
    public static let extraApps = [URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")]

    public static func scan(roots: [URL] = defaultRoots, extra: [URL] = extraApps) -> [AppEntry] {
        let fm = FileManager.default
        var urls: [URL] = []
        for root in roots {
            let items = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil,
                                                     options: [.skipsHiddenFiles])) ?? []
            urls += items.filter { $0.pathExtension == "app" }
        }
        urls += extra.filter { fm.fileExists(atPath: $0.path) }

        var seen = Set<String>()
        var entries: [AppEntry] = []
        for url in urls {
            let bundleID = Bundle(url: url)?.bundleIdentifier
            let key = bundleID ?? url.path
            guard seen.insert(key).inserted else { continue }
            var name = fm.displayName(atPath: url.path)
            if name.hasSuffix(".app") { name.removeLast(4) }
            entries.append(AppEntry(name: name, path: url.path, bundleID: bundleID))
        }
        return entries.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

/// Holds the latest scan. Rebuilt in the background each time the panel opens, so
/// the first keystroke never waits on the disk.
public final class AppIndex: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [AppEntry] = []
    private let roots: [URL]
    private let extra: [URL]
    private let queue = DispatchQueue(label: "notch.appindex", qos: .userInitiated)

    public init(roots: [URL] = AppScanner.defaultRoots, extra: [URL] = AppScanner.extraApps) {
        self.roots = roots
        self.extra = extra
    }

    public var apps: [AppEntry] {
        lock.lock(); defer { lock.unlock() }
        return entries
    }

    public func refresh() {
        queue.async { [self] in
            let scanned = AppScanner.scan(roots: roots, extra: extra)
            lock.lock(); entries = scanned; lock.unlock()
        }
    }

    /// Synchronous scan, for tests and first launch.
    public func refreshNow() {
        let scanned = AppScanner.scan(roots: roots, extra: extra)
        lock.lock(); entries = scanned; lock.unlock()
    }
}
