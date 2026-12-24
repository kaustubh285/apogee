import AppKit

// Claude Code runs `Apogee --claude-hook` for each hook event: record it and exit, with no UI.
ClaudeHookRunner.runIfRequested()

// Accessory app: no Dock icon, no main menu. The notch panel is the whole UI.
let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
