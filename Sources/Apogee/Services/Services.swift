import Foundation
import ApogeeCore

/// The long-lived pieces shared by the notch and the launcher, created once by the
/// app delegate. Audio, system readouts and the app index are written once and used from both.
@MainActor
final class Services {
    let systemMonitor = SystemMonitor()
    let sensorMonitor = SensorMonitor()
    let audioController = AudioController()

    let appIndex = AppIndex()
    let launchCounts = LaunchCounts(fileURL: Services.supportFolder.appendingPathComponent("launch-counts.json"))

    let settings = SettingsStore(fileURL: Services.supportFolder.appendingPathComponent("settings.json"))
    let snippets = SnippetStore(fileURL: Services.supportFolder.appendingPathComponent("snippets.json"))
    lazy var prefs = SettingsModel(store: settings)
    let links = SnippetStore(fileURL: Services.supportFolder.appendingPathComponent("links.json"), starter: LinksProvider.starter)
    let rateStore = RateStore(fileURL: Services.supportFolder.appendingPathComponent("rates.json"))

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
