import AppKit

// Accessory app: no Dock icon, no main menu. The notch panel is the whole UI.
let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
