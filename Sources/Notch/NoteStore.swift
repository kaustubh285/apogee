import AppKit

/// One rough note, kept as a plain text file so any editor can open it:
/// ~/Library/Application Support/Notch/note.md
///
/// Saves are debounced (0.5 s after typing stops) and flushed on quit.
@MainActor
final class NoteStore: ObservableObject {
    @Published var text: String {
        didSet { if text != oldValue { scheduleSave() } }
    }

    let fileURL: URL
    private var saveWork: DispatchWorkItem?
    private var dirty = false

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = support.appendingPathComponent("Notch", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appendingPathComponent("note.md")
        text = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""

        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveNow() }
        }
    }

    private func scheduleSave() {
        dirty = true
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.saveNow() } }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    /// Adds a line at the end (the `note <text>` command) and saves right away.
    func append(_ line: String) {
        var current = text
        if !current.isEmpty, !current.hasSuffix("\n") { current += "\n" }
        text = current + line + "\n"
        saveNow()
    }

    func saveNow() {
        saveWork?.cancel()
        guard dirty else { return }
        do {
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            // Owner-only: an atomic write creates a fresh file with default (0644) permissions.
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            dirty = false
        } catch {
            NSLog("Notch: failed to save note: \(error.localizedDescription)")
        }
    }
}
