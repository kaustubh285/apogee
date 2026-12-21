import SwiftUI

enum NotchTab: String, CaseIterable, Identifiable {
    case orbit = "Orbit"
    case notes = "Notes"
    case audio = "Audio"
    case system = "System"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .orbit: "circle.circle"
        case .notes: "note.text"
        case .audio: "speaker.wave.2"
        case .system: "gauge.with.dots.needle.33percent"
        }
    }
}

@MainActor
final class NotchViewModel: ObservableObject {
    /// closed: the pill. glance: hover, one row of live readouts. open: the full tabbed panel
    /// (clicking the notch; goes away once Audio, System and Notes are launcher commands).
    enum State { case closed, glance, open }

    @Published var state: State = .closed
    /// A one-off swell of the closed pill, used by the first-run card.
    @Published var isPulsing = false
    @Published var selectedTab: NotchTab = .orbit
    /// Bumped when the hotkey opens the notch, so the capture field can grab focus.
    @Published var focusRequest = 0
    /// The last focus request a text input acted on. Not published: it only prevents a
    /// hover-open from re-focusing (which would make the panel key and pin it open).
    var handledFocusRequest = 0

    @Published var closedSize: CGSize
    let openSize = CGSize(width: 640, height: 300)

    init(closedSize: CGSize) {
        self.closedSize = closedSize
    }

    var isOpen: Bool { state == .open }
    var isGlance: Bool { state == .glance }
    var isClosed: Bool { state == .closed }

    /// Wider than the notch so there is room beside the cutout, and tall enough for the
    /// header and readouts to sit below it (content behind the cutout would be hidden).
    var glanceSize: CGSize { CGSize(width: max(300, closedSize.width + 90), height: closedSize.height + 48) }

    var currentSize: CGSize {
        switch state {
        case .closed: closedSize
        case .glance: glanceSize
        case .open: openSize
        }
    }

    /// Springs keep their velocity when retargeted, so hovering in and out mid-animation
    /// never jumps. A little bounce on open reads as "alive"; close settles with less.
    static let openAnimation = Animation.spring(duration: 0.5, bounce: 0.28)
    static let closeAnimation = Animation.spring(duration: 0.4, bounce: 0.12)
}
