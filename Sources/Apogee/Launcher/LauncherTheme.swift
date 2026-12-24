import AppKit
import SwiftUI

/// Colors from the design: the same ink in light and dark, resolved per appearance so the
/// panel follows the system setting. Only the system accent ever carries color.
enum LauncherTheme {
    private static func dynamic(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }

    private static func white(_ a: CGFloat) -> NSColor { NSColor(white: 1, alpha: a) }
    private static func black(_ a: CGFloat) -> NSColor { NSColor(white: 0, alpha: a) }

    static let text = dynamic(dark: NSColor(red: 0.961, green: 0.961, blue: 0.969, alpha: 1),
                              light: NSColor(red: 0.114, green: 0.114, blue: 0.122, alpha: 1))
    static let text2 = dynamic(dark: NSColor(red: 0.961, green: 0.961, blue: 0.969, alpha: 0.68),
                               light: NSColor(red: 0.114, green: 0.114, blue: 0.122, alpha: 0.68))
    static let text3 = dynamic(dark: NSColor(red: 0.961, green: 0.961, blue: 0.969, alpha: 0.58),
                               light: NSColor(red: 0.114, green: 0.114, blue: 0.122, alpha: 0.62))
    static let rowSelected = dynamic(dark: white(0.09), light: black(0.06))
    static let hairline = dynamic(dark: white(0.10), light: black(0.09))
    static let chip = dynamic(dark: white(0.12), light: black(0.07))
    static let card = dynamic(dark: white(0.07), light: black(0.045))
    static let border = dynamic(dark: white(0.13), light: black(0.10))
    /// The panel's ink: 74% near-black (78% near-white in light), over a system blur. Dense, not glassy.
    static let panelFill = dynamic(dark: NSColor(srgbRed: 30 / 255, green: 30 / 255, blue: 34 / 255, alpha: 0.74),
                                   light: NSColor(srgbRed: 250 / 255, green: 250 / 255, blue: 252 / 255, alpha: 0.78))
    /// Text on top of the accent color (the "✓ Copied" chip).
    static let onAccent = Color(red: 0.043, green: 0.071, blue: 0.125)
    static let accent = Color.accentColor
    /// Claude's clay, from the design (#E8896A), for the spark and the "Needs you" tag.
    static let clay = Color(red: 232 / 255, green: 137 / 255, blue: 106 / 255)
    static let onClay = Color(red: 26 / 255, green: 14 / 255, blue: 9 / 255)
}
