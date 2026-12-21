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

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        TextShortcuts.handle(event, in: self) || super.performKeyEquivalent(with: event)
    }

    // macOS normally pushes windows below the menu bar; keep ours exactly where we put it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}
