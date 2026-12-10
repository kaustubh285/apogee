import AppKit

/// Borderless, transparent, non-activating panel that sits above the menu bar.
///
/// It is created at the size of the fully opened notch and never resizes. Only the
/// SwiftUI shape inside it animates (the "fixed canvas, animated mask" approach), which
/// avoids janky window-frame animations. Clicks pass through the transparent area via
/// `ignoresMouseEvents`, which the controller toggles based on where the cursor is.
final class NotchPanel: NSPanel {
    init(frame: CGRect) {
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isFloatingPanel = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        level = .mainMenu + 3
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        ignoresMouseEvents = true
    }

    // Needed so text fields inside the notch can receive typing.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// The app has no menu bar, so the Edit-menu shortcuts (⌘A/C/V/X/Z) would never reach
    /// text fields. Route them to the focused text view directly.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command), !flags.contains(.control), !flags.contains(.option),
              let key = event.charactersIgnoringModifiers?.lowercased(),
              let responder = firstResponder else {
            return super.performKeyEquivalent(with: event)
        }
        let shift = flags.contains(.shift)

        if key == "z" {
            guard let undo = responder.undoManager else { return super.performKeyEquivalent(with: event) }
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
        if let action, NSApp.sendAction(action, to: responder, from: self) { return true }
        return super.performKeyEquivalent(with: event)
    }

    // macOS normally pushes windows below the menu bar; keep ours exactly where we put it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}
