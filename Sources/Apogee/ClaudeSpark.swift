import SwiftUI

/// The four-point Claude spark from the design, as a shape so it takes any fill.
struct ClaudeSpark: Shape {
    func path(in rect: CGRect) -> Path {
        // The design's 24 x 24 path: "M12 2C12.6 7.5 16.5 11.4 22 12C16.5 12.6 12.6 16.5 12 22C11.4 16.5 7.5 12.6 2 12C7.5 11.4 11.4 7.5 12 2Z"
        let sx = rect.width / 24, sy = rect.height / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy) }
        var path = Path()
        path.move(to: p(12, 2))
        path.addCurve(to: p(22, 12), control1: p(12.6, 7.5), control2: p(16.5, 11.4))
        path.addCurve(to: p(12, 22), control1: p(16.5, 12.6), control2: p(12.6, 16.5))
        path.addCurve(to: p(2, 12), control1: p(11.4, 16.5), control2: p(7.5, 12.6))
        path.addCurve(to: p(12, 2), control1: p(7.5, 11.4), control2: p(11.4, 7.5))
        path.closeSubpath()
        return path
    }
}
