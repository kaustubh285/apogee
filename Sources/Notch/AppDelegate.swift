import AppKit
import NotchCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let services = Services()
    private var notch: NotchController?
    private var launcher: LauncherController?
    private var hotKey: HotKey?
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let notch = NotchController(services: services)
        notch.show()
        self.notch = notch

        services.appIndex.refreshNow()
        let apps = AppsProvider(
            apps: { [appIndex = services.appIndex] in appIndex.apps },
            counts: services.launchCounts,
            open: { app in
                let url = URL(fileURLWithPath: app.path)
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            },
            reveal: { app in
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)])
            }
        )
        // Providers in resolution order. More land in later phases.
        let launcher = LauncherController(providers: [apps])
        // Rebuild the app list in the background each time the panel opens.
        launcher.onWillOpen = { [appIndex = services.appIndex] in appIndex.refresh() }
        self.launcher = launcher

        // Option + Space toggles the launcher.
        hotKey = HotKey(keyCode: HotKey.Key.space, modifiers: [.option]) { [weak launcher] in
            launcher?.toggle()
        }

        installStatusItem()
    }

    /// A tiny menu bar item so the app can be quit without Activity Monitor.
    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "capsule.portrait.fill", accessibilityDescription: "Notch")
        let menu = NSMenu()
        menu.addItem(withTitle: "Open Launcher  (⌥Space)", action: #selector(openLauncher), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Open Notch", action: #selector(openNotch), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Notch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    @objc private func openLauncher() { launcher?.toggle() }
    @objc private func openNotch() { notch?.toggleFromHotKey() }
}
