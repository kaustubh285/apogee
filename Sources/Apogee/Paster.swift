import AppKit
import ApplicationServices

/// ⌥↵ on a snippet: put the text on the clipboard, go back to the app you came from, and send ⌘V.
///
/// Sending a keystroke needs Accessibility permission. It is asked for once, the first time you
/// paste, and never again; without it the text is still on the clipboard to paste yourself.
/// The text is marked concealed and the old clipboard comes back after the paste.
/// Nothing here watches your keystrokes.
@MainActor
enum Paster {
    private static let askedKey = "accessibilityAsked"

    /// Clipboard managers that follow the nspasteboard.org convention skip items marked this way.
    static let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

    /// Puts snippet text on the clipboard marked as concealed, so clipboard managers do not keep it.
    static func copyConcealed(_ text: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
        board.setData(Data(), forType: concealedType)
    }

    static func paste(_ text: String, into app: NSRunningApplication?) {
        let board = NSPasteboard.general
        let previous = snapshot(board)
        copyConcealed(text)
        let ours = board.changeCount

        guard AXIsProcessTrusted() else {
            requestAccessOnce()
            return
        }
        app?.activate()
        // Give the panel a moment to go away and the app to take focus back.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { sendCommandV() }
        // Put the clipboard back as it was, unless something else was copied in the meantime.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard board.changeCount == ours else { return }
            restore(previous, to: board)
        }
    }

    private static func snapshot(_ board: NSPasteboard) -> [[(NSPasteboard.PasteboardType, Data)]] {
        (board.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
    }

    private static func restore(_ items: [[(NSPasteboard.PasteboardType, Data)]], to board: NSPasteboard) {
        board.clearContents()
        let restored = items.map { entries -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in entries { item.setData(data, forType: type) }
            return item
        }
        if !restored.isEmpty { board.writeObjects(restored) }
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
