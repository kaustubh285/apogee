import AppKit

/// The menu bar icon from the design: a notch silhouette. Idle it is a template image, so it
/// follows the menu bar tint. While the mic or camera is live it gains a colored dot (the only
/// color it ever carries), drawn with the live label color so it still adapts to the bar.
enum MenuBarIcon {
    static let mic = NSColor(srgbRed: 0xF2 / 255, green: 0xB2 / 255, blue: 0x4A / 255, alpha: 1)
    static let camera = NSColor(srgbRed: 0x5F / 255, green: 0xE0 / 255, blue: 0xB5 / 255, alpha: 1)

    static func image(mic micOn: Bool, camera cameraOn: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 13)
        let live = micOn || cameraOn
        let image = NSImage(size: size, flipped: true) { _ in
            let k: CGFloat = 0.5523 * 4
            let path = NSBezierPath()
            path.move(to: NSPoint(x: 2, y: 1.5))
            path.line(to: NSPoint(x: 16, y: 1.5))
            path.line(to: NSPoint(x: 16, y: 6.5))
            path.curve(to: NSPoint(x: 12, y: 10.5), controlPoint1: NSPoint(x: 16, y: 6.5 + k), controlPoint2: NSPoint(x: 12 + k, y: 10.5))
            path.line(to: NSPoint(x: 6, y: 10.5))
            path.curve(to: NSPoint(x: 2, y: 6.5), controlPoint1: NSPoint(x: 6 - k, y: 10.5), controlPoint2: NSPoint(x: 2, y: 6.5 + k))
            path.close()
            path.lineWidth = 1.6
            path.lineJoinStyle = .round
            (live ? NSColor.labelColor : NSColor.black).setStroke()
            path.stroke()

            var x: CGFloat = 13.5
            for (on, color) in [(micOn, mic), (cameraOn, camera)] where on {
                color.setFill()
                NSBezierPath(ovalIn: NSRect(x: x - 2, y: 3.5, width: 4, height: 4)).fill()
                x -= 5
            }
            return true
        }
        image.isTemplate = !live
        image.accessibilityDescription = micOn ? "Apogee, microphone in use" : cameraOn ? "Apogee, camera in use" : "Apogee"
        return image
    }
}
