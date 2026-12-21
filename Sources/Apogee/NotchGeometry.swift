import AppKit

/// Measures the physical notch on the built-in display.
///
/// Approach borrowed from supreme-notch (MIT): the notch height is the top safe-area
/// inset, and its width is whatever lies between the two auxiliary top areas
/// (the menu bar regions left and right of the notch).
struct NotchGeometry {
    let screen: NSScreen
    /// Size of the physical notch (or a fake one on screens without a notch).
    let notchSize: CGSize
    let hasPhysicalNotch: Bool

    static let fallbackSize = CGSize(width: 190, height: 32)

    init(screen: NSScreen) {
        self.screen = screen
        let insetTop = screen.safeAreaInsets.top
        if insetTop > 0,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            let width = screen.frame.width - left.width - right.width
            if width.isFinite, width > 80 {
                notchSize = CGSize(width: width, height: insetTop)
                hasPhysicalNotch = true
                return
            }
        }
        // No notch (external display or notchless Mac): fake one the height of the menu bar.
        let menuBarHeight = screen.frame.maxY - screen.visibleFrame.maxY
        notchSize = CGSize(
            width: Self.fallbackSize.width,
            height: menuBarHeight > 0 ? menuBarHeight : Self.fallbackSize.height
        )
        hasPhysicalNotch = false
    }

    /// Prefer the built-in screen with a notch; otherwise the main screen.
    static func preferredScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens.first
    }

    /// Frame (screen coordinates) for a window of `size` pinned to the top center of the screen.
    func topCenteredFrame(size: CGSize) -> CGRect {
        CGRect(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }
}
