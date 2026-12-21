import AppKit

/// The app has no menu bar, so the Edit-menu shortcuts (⌘A/C/V/X/Z) never reach text
/// fields on their own. Panels call this from `performKeyEquivalent` to route them
/// to the focused responder.
enum TextShortcuts {
    @MainActor
    static func handle(_ event: NSEvent, in window: NSWindow) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command), !flags.contains(.control), !flags.contains(.option),
              let key = event.charactersIgnoringModifiers?.lowercased(),
              let responder = window.firstResponder else { return false }
        let shift = flags.contains(.shift)

        if key == "z" {
            guard let undo = responder.undoManager else { return false }
            if shift { if undo.canRedo { undo.redo() } } else if undo.canUndo { undo.undo() }
            return true
        }

        let action: Selector? = switch (key, shift) {
        case ("a", false): #selector(NSText.selectAll(_:))
        case ("c", false): #selector(NSText.copy(_:))
        case ("v", false): #selector(NSText.paste(_:))
        case ("x", false): #selector(NSText.cut(_:))
        default: nil
        }
        if let action { return NSApp.sendAction(action, to: responder, from: window) }
        return false
    }
}
