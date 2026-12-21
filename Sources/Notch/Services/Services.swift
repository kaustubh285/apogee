import Foundation
import NotchCore

/// The long-lived pieces shared by the notch and the launcher, created once by the
/// app delegate. Audio, System and Notes are written once and used from both.
@MainActor
final class Services {
    let systemMonitor = SystemMonitor()
    let sensorMonitor = SensorMonitor()
    let noteStore = NoteStore()
    let audioController = AudioController()

    let appIndex = AppIndex()
    let launchCounts = LaunchCounts(fileURL: Services.supportFolder.appendingPathComponent("launch-counts.json"))

    let settings = SettingsStore(fileURL: Services.supportFolder.appendingPathComponent("settings.json"))
    let snippets = SnippetStore(fileURL: Services.supportFolder.appendingPathComponent("snippets.json"))
    let rateStore = RateStore(fileURL: Services.supportFolder.appendingPathComponent("rates.json"))

    static var supportFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Notch", isDirectory: true)
    }
}
