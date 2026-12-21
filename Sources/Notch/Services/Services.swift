import Foundation
import NotchCore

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
    let links = SnippetStore(fileURL: Services.supportFolder.appendingPathComponent("links.json"), starter: LinksProvider.starter)
    let rateStore = RateStore(fileURL: Services.supportFolder.appendingPathComponent("rates.json"))

    static var supportFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Notch", isDirectory: true)
    }
}
