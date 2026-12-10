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
    enum State { case closed, open }

    @Published var state: State = .closed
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
    var currentSize: CGSize { isOpen ? openSize : closedSize }

    /// Springs keep their velocity when retargeted, so hovering in and out mid-animation
    /// never jumps. A little bounce on open reads as "alive"; close settles with less.
    static let openAnimation = Animation.spring(duration: 0.5, bounce: 0.28)
    static let closeAnimation = Animation.spring(duration: 0.4, bounce: 0.12)
}
