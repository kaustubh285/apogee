import AppKit

/// Borderless, transparent, non-activating panel that sits above the menu bar.
///
/// It is created at the size of the glance (plus room for the spring overshoot and shadow) and
/// never resizes. Only the SwiftUI shape inside it animates (the "fixed canvas, animated mask"
/// approach), which avoids janky window-frame animations. Clicks pass through the transparent
/// area via `ignoresMouseEvents`, which the controller toggles based on where the cursor is.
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
        level = .mainMenu + 3
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        ignoresMouseEvents = true
    }

    // The notch never takes typing any more: everything you type lives in the launcher.
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    // macOS normally pushes windows below the menu bar; keep ours exactly where we put it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}
