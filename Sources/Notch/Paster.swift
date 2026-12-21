import AppKit
import ApplicationServices

/// ⌥↵ on a snippet: put the text on the clipboard, go back to the app you came from, and send ⌘V.
///
/// Sending a keystroke needs Accessibility permission. It is asked for once, the first time you
/// paste, and never again; without it the text is still on the clipboard to paste yourself.
/// Nothing here watches your keystrokes.
@MainActor
enum Paster {
    private static let askedKey = "accessibilityAsked"

    static func paste(_ text: String, into app: NSRunningApplication?) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)

        guard AXIsProcessTrusted() else {
            requestAccessOnce()
            return
        }
        app?.activate()
        // Give the panel a moment to go away and the app to take focus back.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { sendCommandV() }
    }

    private static func requestAccessOnce() {
        guard !UserDefaults.standard.bool(forKey: askedKey) else { return }
        UserDefaults.standard.set(true, forKey: askedKey)
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    private static func sendCommandV() {
        let vKey: CGKeyCode = 9
        let source = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: down)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }
}
