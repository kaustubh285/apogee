import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: NotchController?
    private var hotKey: HotKey?
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = NotchController()
        controller.show()
        self.controller = controller

        // Control + Option + Space toggles the notch and focuses it for keyboard input.
        hotKey = HotKey(keyCode: HotKey.Key.space, modifiers: [.control, .option]) { [weak controller] in
            controller?.toggleFromHotKey()
        }

        installStatusItem()
    }

    /// A tiny menu bar item so the app can be quit without Activity Monitor.
    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "capsule.portrait.fill", accessibilityDescription: "Notch")
        let menu = NSMenu()
        menu.addItem(withTitle: "Open Notch  (⌃⌥Space)", action: #selector(openNotch), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Notch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    @objc private func openNotch() {
        controller?.toggleFromHotKey()
    }
}
