import SwiftUI

@MainActor
final class NotchViewModel: ObservableObject {
    /// closed: the pill (with mic and camera dots while they are live).
    /// glance: hover, one header line and one row of live readouts.
    enum State { case closed, glance }

    @Published var state: State = .closed
    /// A one-off swell of the closed pill, used by the first-run card.
    @Published var isPulsing = false
    @Published var closedSize: CGSize

    init(closedSize: CGSize) {
        self.closedSize = closedSize
    }

    var isGlance: Bool { state == .glance }
    var isClosed: Bool { state == .closed }

    /// Wider than the notch so there is room beside the cutout, and tall enough for the
    /// header and readouts to sit below it (content behind the cutout would be hidden).
    var glanceSize: CGSize { CGSize(width: max(300, closedSize.width + 90), height: closedSize.height + 48) }

    var currentSize: CGSize { isGlance ? glanceSize : closedSize }

    /// Springs keep their velocity when retargeted, so hovering in and out mid-animation
    /// never jumps. A little bounce on open reads as "alive"; close settles with less.
    static let openAnimation = Animation.spring(duration: 0.5, bounce: 0.28)
    static let closeAnimation = Animation.spring(duration: 0.4, bounce: 0.12)
}
