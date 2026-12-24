import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// A folder of plain text notes, searchable in well under a millisecond however many there are.
///
/// Nothing reads the notes while you type. The text is kept in an SQLite full-text index (the SQLite that ships
/// with macOS, with FTS5), stored in Apogee's data folder. The index is brought up to date in the background
/// each time the launcher opens by comparing file sizes and modification dates, so only notes that changed
/// are read again. The notes stay ordinary `.md` and `.txt` files that any editor, `grep` or `rg` can use.
public final class NoteLibrary: @unchecked Sendable {
    public struct Hit: Equatable, Sendable {
        public let path: String
        public let title: String
        public let snippet: String
        public let modified: Date
    }

    public static let extensions: Set<String> = ["md", "markdown", "txt"]
    /// A note larger than this is skipped, and the library stops at this many files, to bound memory and time.
    static let maxFileBytes = 5_000_000
    static let maxFiles = 20_000

    private let lock = NSLock()
    private var db: OpaquePointer?
    private var folderURL: URL
    private let defaultFolder: URL

    /// `databaseURL` nil keeps the index in memory (tests).
    public init(defaultFolder: URL, folder: URL? = nil, databaseURL: URL?) {
        self.defaultFolder = Self.canonical(defaultFolder)
        folderURL = Self.canonical(folder ?? defaultFolder)   // so paths match what the folder scan reports
        if let databaseURL {
            try? FileManager.default.createDirectory(at: databaseURL.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                     attributes: [.posixPermissions: 0o700])
        }
        guard sqlite3_open_v2(databaseURL?.path ?? ":memory:", &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            db = nil
            return
        }
        if let databaseURL { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: databaseURL.path) }
        // The index can always be rebuilt from the notes, so it trades durability for speed.
        exec("PRAGMA synchronous = OFF")
        exec("""
            CREATE TABLE IF NOT EXISTS docs(id INTEGER PRIMARY KEY, path TEXT UNIQUE NOT NULL, mtime REAL NOT NULL, size INTEGER NOT NULL, title TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value TEXT);
            CREATE VIRTUAL TABLE IF NOT EXISTS fts USING fts5(title, body, tokenize = 'unicode61 remove_diacritics 2', prefix = '2 3');
            """)
        // An index built for another folder is thrown away.
        if meta("folder") != folderURL.path { resetIndex() }
    }

    /// The folder with symlinks resolved the way the file system reports them (`/var` is `/private/var`), so the paths
    /// stored in the index match the ones a folder scan finds. (`resolvingSymlinksInPath` strips `/private`, so it is not used.)
    static func canonical(_ url: URL) -> URL {
        guard let resolved = realpath(url.path, nil) else { return url }
        defer { free(resolved) }
        return URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
    }

    deinit { if let db { sqlite3_close(db) } }

    public var folder: URL {
        lock.lock(); defer { lock.unlock() }
        return folderURL
    }

    public var isUsingDefaultFolder: Bool { folder.standardizedFileURL == defaultFolder.standardizedFileURL }

    /// Points the library at another folder (nil: the default). The index is rebuilt on the next `sync()`.
    public func setFolder(_ url: URL?) {
        let target = Self.canonical(url ?? defaultFolder)
        lock.lock()
        let changed = target.standardizedFileURL != folderURL.standardizedFileURL
        if changed { folderURL = target }
        lock.unlock()
        if changed { lock.lock(); resetIndexLocked(); lock.unlock() }
    }

    public var count: Int {
        lock.lock(); defer { lock.unlock() }
        var n = 0
        query("SELECT COUNT(*) FROM docs", []) { n = Int(sqlite3_column_int64($0, 0)) }
        return n
    }

    // MARK: Keeping the index current

    /// Compares the folder with the index and reads only what changed. Run it off the main thread.
    /// Returns true when anything was added, changed or removed.
    @discardableResult
    public func sync() -> Bool {
        let root = folder
        let fm = FileManager.default
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)

        struct Known { let id: Int64; let mtime: Double; let size: Int64 }
        var known: [String: Known] = [:]
        lock.lock()
        query("SELECT id, path, mtime, size FROM docs", []) {
            known[String(cString: sqlite3_column_text($0, 1))] = Known(id: sqlite3_column_int64($0, 0), mtime: sqlite3_column_double($0, 2), size: sqlite3_column_int64($0, 3))
        }
        lock.unlock()

        var seen = Set<String>()
        var changes: [(path: String, mtime: Double, size: Int64)] = []
        let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey]
        if let walker = fm.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
            for case let url as URL in walker {
                guard Self.extensions.contains(url.pathExtension.lowercased()),
                      let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true,
                      let size = values.fileSize, size <= Self.maxFileBytes else { continue }
                seen.insert(url.path)
                if seen.count > Self.maxFiles { break }
                let mtime = values.contentModificationDate?.timeIntervalSince1970 ?? 0
                if let k = known[url.path], k.mtime == mtime, k.size == Int64(size) { continue }
                changes.append((url.path, mtime, Int64(size)))
            }
        }
        let gone = known.filter { !seen.contains($0.key) }

        // Changed notes, in small batches so a search typed meanwhile is never kept waiting for long.
        var index = 0
        while index < changes.count {
            let batch = changes[index..<min(index + 25, changes.count)]
            index += 25
            let prepared: [(String, Double, Int64, String, String)] = batch.compactMap { change in
                guard let text = Self.readText(change.path) else { return nil }
                return (change.path, change.mtime, change.size, Self.title(of: text, path: change.path), text)
            }
            lock.lock()
            exec("BEGIN")
            for (path, mtime, size, title, text) in prepared { upsertLocked(path: path, mtime: mtime, size: size, title: title, body: text, existing: known[path]?.id) }
            exec("COMMIT")
            lock.unlock()
        }
        if !gone.isEmpty {
            lock.lock()
            exec("BEGIN")
            for (_, k) in gone { deleteLocked(id: k.id) }
            exec("COMMIT")
            lock.unlock()
        }
        return !changes.isEmpty || !gone.isEmpty
    }

    private func upsertLocked(path: String, mtime: Double, size: Int64, title: String, body: String, existing: Int64?) {
        var id = existing
        if let existing {
            run("UPDATE docs SET mtime = ?, size = ?, title = ? WHERE id = ?", [.double(mtime), .int(size), .text(title), .int(existing)])
            run("DELETE FROM fts WHERE rowid = ?", [.int(existing)])
        } else {
            run("INSERT OR REPLACE INTO docs(path, mtime, size, title) VALUES(?, ?, ?, ?)", [.text(path), .double(mtime), .int(size), .text(title)])
            id = sqlite3_last_insert_rowid(db)
        }
        guard let id else { return }
        run("INSERT INTO fts(rowid, title, body) VALUES(?, ?, ?)", [.int(id), .text(title), .text(body)])
    }

    private func deleteLocked(id: Int64) {
        run("DELETE FROM fts WHERE rowid = ?", [.int(id)])
        run("DELETE FROM docs WHERE id = ?", [.int(id)])
    }

    // MARK: Searching

    /// Every word must start some word in the note (so `lab res` finds "lab results"). Best match first,
    /// with a hit in the title counting for more. Safe for any text: operators and quotes are neutralized.
    public func search(_ text: String, limit: Int = 3) -> [Hit] {
        let words = Self.words(in: text)
        guard !words.isEmpty else { return [] }
        let match = words.map { "\"\($0)\"*" }.joined(separator: " ")
        return hits("""
            SELECT d.path, d.title, snippet(fts, 1, '', '', '…', 14), d.mtime
            FROM fts JOIN docs d ON d.id = fts.rowid
            WHERE fts MATCH ? ORDER BY bm25(fts, 6.0, 1.0) LIMIT ?
            """, [.text(match), .int(Int64(limit))])
    }

    public func recent(limit: Int = 5) -> [Hit] {
        hits("SELECT path, title, '', mtime FROM docs ORDER BY mtime DESC LIMIT ?", [.int(Int64(limit))])
    }

    /// The indexed notes at these paths, in the order given. Paths that are gone from the index are left out.
    public func hits(forPaths paths: [String]) -> [Hit] {
        paths.compactMap { path in
            hits("SELECT path, title, '', mtime FROM docs WHERE path = ?", [.text(path)]).first
        }
    }

    static func words(in text: String) -> [String] {
        text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).prefix(8).map { $0 }
    }

    private func hits(_ sql: String, _ binds: [Bind]) -> [Hit] {
        lock.lock(); defer { lock.unlock() }
        var out: [Hit] = []
        query(sql, binds) { stmt in
            let snippet = String(cString: sqlite3_column_text(stmt, 2))
                .split(whereSeparator: \.isNewline).joined(separator: " ")
                .trimmingCharacters(in: .whitespaces)
            out.append(Hit(path: String(cString: sqlite3_column_text(stmt, 0)), title: String(cString: sqlite3_column_text(stmt, 1)),
                           snippet: snippet, modified: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 3))))
        }
        return out
    }

    // MARK: Writing and reading notes

    /// Saves a new note as `2026-12-24 0930 pick up the lab results.md` and adds it to the index at once.
    @discardableResult
    public func create(_ text: String, now: Date = Date()) -> URL? {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return nil }
        let root = folder
        let fm = FileManager.default
        try? fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: isUsingDefaultFolder ? [.posixPermissions: 0o700] : nil)

        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd HHmm"
        let slug = String(Self.title(of: body, path: "").unicodeScalars.map { CharacterSet.alphanumerics.contains($0) || $0 == " " ? Character($0) : " " }
            .split(separator: " ").joined(separator: " ").prefix(40))
        var name = "\(stamp.string(from: now)) \(slug)".trimmingCharacters(in: .whitespaces)
        var url = root.appendingPathComponent(name + ".md")
        var n = 2
        while fm.fileExists(atPath: url.path) { name = name.replacingOccurrences(of: #" \(\d+\)$"#, with: "", options: .regularExpression) + " (\(n))"; url = root.appendingPathComponent(name + ".md"); n += 1 }

        guard (try? Data((body + "\n").utf8).write(to: url, options: .atomic)) != nil else { return nil }
        if isUsingDefaultFolder { try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path) }

        let attrs = try? fm.attributesOfItem(atPath: url.path)
        let mtime = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? now.timeIntervalSince1970
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? Int64(body.utf8.count + 1)
        lock.lock()
        exec("BEGIN")
        upsertLocked(path: url.path, mtime: mtime, size: size, title: Self.title(of: body, path: url.path), body: body, existing: nil)
        exec("COMMIT")
        lock.unlock()
        return url
    }

    /// The whole note, for copying and pasting. Read when you press ↵, never while typing.
    public func read(_ path: String) -> String? { Self.readText(path) }

    static func readText(_ path: String) -> String? {
        guard let data = FileManager.default.contents(atPath: path), data.count <= maxFileBytes else { return nil }
        return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }

    /// The first non-empty line, without markdown heading marks. Falls back to the file name.
    static func title(of text: String, path: String) -> String {
        for line in text.split(whereSeparator: \.isNewline) {
            let t = line.trimmingCharacters(in: CharacterSet(charactersIn: "# \t"))
            if !t.isEmpty { return String(t.prefix(120)) }
        }
        return URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
    }

    // MARK: SQLite plumbing (callers hold the lock, except init)

    private enum Bind { case text(String), int(Int64), double(Double) }

    private func resetIndex() { lock.lock(); resetIndexLocked(); lock.unlock() }

    private func resetIndexLocked() {
        exec("DELETE FROM docs; DELETE FROM fts;")
        run("INSERT OR REPLACE INTO meta(key, value) VALUES('folder', ?)", [.text(folderURL.path)])
    }

    private func meta(_ key: String) -> String? {
        var value: String?
        query("SELECT value FROM meta WHERE key = ?", [.text(key)]) { value = String(cString: sqlite3_column_text($0, 0)) }
        return value
    }

    private func exec(_ sql: String) { if let db { sqlite3_exec(db, sql, nil, nil, nil) } }

    private func run(_ sql: String, _ binds: [Bind]) { query(sql, binds) { _ in } }

    private func query(_ sql: String, _ binds: [Bind], row: (OpaquePointer) -> Void) {
        guard let db else { return }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
        defer { sqlite3_finalize(stmt) }
        for (i, bind) in binds.enumerated() {
            let n = Int32(i + 1)
            switch bind {
            case .text(let s): sqlite3_bind_text(stmt, n, s, -1, SQLITE_TRANSIENT)
            case .int(let v): sqlite3_bind_int64(stmt, n, v)
            case .double(let v): sqlite3_bind_double(stmt, n, v)
            }
        }
        while sqlite3_step(stmt) == SQLITE_ROW { row(stmt) }
    }
}
