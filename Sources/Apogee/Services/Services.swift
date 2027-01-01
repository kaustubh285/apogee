import Foundation
import ApogeeCore

/// The long-lived pieces shared by the notch and the launcher, created once by the
/// app delegate. Audio, system readouts and the app index are written once and used from both.
@MainActor
final class Services {
    let systemMonitor = SystemMonitor()
    let sensorMonitor = SensorMonitor()
    let audioController = AudioController()
    let hyper = HyperKeyController()
    let claude = ClaudeMonitor(folder: ClaudeStore.folder(in: Services.supportFolder))

    let appIndex = AppIndex()
    let launchCounts = LaunchCounts(fileURL: Services.supportFolder.appendingPathComponent("launch-counts.json"))

    let settings = SettingsStore(fileURL: Services.supportFolder.appendingPathComponent("settings.json"))
    let snippets = SnippetStore(fileURL: Services.supportFolder.appendingPathComponent("snippets.json"))
    lazy var notes = NoteLibrary(
        defaultFolder: Services.supportFolder.appendingPathComponent("Notes", isDirectory: true),
        folder: Services.notesFolder(from: settings.current),
        databaseURL: Services.supportFolder.appendingPathComponent("notes-index.sqlite"))
    let notePins = NotePins(fileURL: Services.supportFolder.appendingPathComponent("pinned-notes.json"))
    lazy var prefs = SettingsModel(store: settings)
    let links = SnippetStore(fileURL: Services.supportFolder.appendingPathComponent("links.json"), starter: LinksProvider.starter)
    let rateStore = RateStore(fileURL: Services.supportFolder.appendingPathComponent("rates.json"))

    /// The folder chosen in Settings, or nil for the default one.
    static func notesFolder(from settings: Settings) -> URL? {
        settings.notesFolder.isEmpty ? nil : URL(fileURLWithPath: (settings.notesFolder as NSString).expandingTildeInPath, isDirectory: true)
    }

    private static var lockedDown = false

    /// `~/Library/Application Support/Apogee`. The app used to be called Notch; its folder is moved over once.
    static var supportFolder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("Apogee", isDirectory: true)
        let old = base.appendingPathComponent("Notch", isDirectory: true)
        let fm = FileManager.default
        if !fm.fileExists(atPath: folder.path), fm.fileExists(atPath: old.path) {
            try? fm.moveItem(at: old, to: folder)
        }
        if !lockedDown { lockedDown = true; PrivateFile.lockDown(folder: folder) }
        return folder
    }
}
