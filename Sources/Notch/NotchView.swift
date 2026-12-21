import AppKit
import SwiftUI

struct NotchView: View {
    @ObservedObject var viewModel: NotchViewModel
    let systemMonitor: SystemMonitor
    @ObservedObject var sensors: SensorMonitor
    let notes: NoteStore
    let audio: AudioController

    private var topRadius: CGFloat {
        switch viewModel.state { case .closed: 6; case .glance: 10; case .open: 14 }
    }
    private var bottomRadius: CGFloat {
        switch viewModel.state { case .closed: 10; case .glance: 22; case .open: 28 }
    }

    /// Width of each "wing" the closed notch grows while the mic or camera is live. Pixels
    /// behind the physical cutout don't exist, so the indicator dots need visible room beside it.
    static let sensorWing: CGFloat = 22

    private var showsSensorDots: Bool { viewModel.isClosed && sensors.isActive }

    private var size: CGSize {
        var size = viewModel.currentSize
        if showsSensorDots { size.width += Self.sensorWing * 2 }
        if viewModel.isPulsing { size.width += 18; size.height += 3 }
        return size
    }

    var body: some View {
        let shape = NotchShape(topRadius: topRadius, bottomRadius: bottomRadius)
        let palette = sensors.palette
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                // Everything inside is clipped to the (animating) notch shape, so content
                // can never spill past the edges while it grows or shrinks.
                ZStack(alignment: .top) {
                    Color.black

                    // Background hue. Always in the hierarchy (only color and opacity change):
                    // a view inserted mid-animation would jump straight to its final layout.
                    Rectangle()
                        .fill(palette?.hue ?? .black)
                        .mask(
                            LinearGradient(
                                stops: [.init(color: .clear, location: 0.45), .init(color: .white.opacity(0.35), location: 1)],
                                startPoint: .top, endPoint: .bottom
                            )
                        )
                        // Open only: the closed notch stays pure black and uses dots instead.
                        .opacity(viewModel.isOpen && palette != nil ? 1 : 0)

                    // Glance wash: the signal color fading out from the top, as in the design.
                    Rectangle()
                        .fill(palette?.accent ?? .black)
                        .mask(LinearGradient(stops: [.init(color: .white.opacity(0.18), location: 0), .init(color: .clear, location: 0.7)],
                                             startPoint: .top, endPoint: .bottom))
                        .opacity(viewModel.isGlance && palette != nil ? 1 : 0)

                    if viewModel.isGlance {
                        GlanceView(systemMonitor: systemMonitor, sensors: sensors)
                            .padding(.top, viewModel.closedSize.height + 2)
                            .padding(.horizontal, topRadius + 8)
                            .frame(width: viewModel.glanceSize.width + topRadius * 2, height: viewModel.glanceSize.height, alignment: .top)
                            .transition(.contentReveal)
                    }

                    if viewModel.isOpen {
                        OpenContentView(viewModel: viewModel, systemMonitor: systemMonitor, sensors: sensors, notes: notes, audio: audio)
                            .padding(.top, viewModel.closedSize.height + 2)
                            .padding(.horizontal, topRadius + 18)
                            .padding(.bottom, 16)
                            .frame(width: viewModel.openSize.width + topRadius * 2, height: viewModel.openSize.height, alignment: .top)
                            .transition(.contentReveal)
                    }
                }
                .clipShape(shape)

                // Indicator dots in the right wing, where macOS puts its own indicator.
                SensorDots(mic: sensors.micActive, camera: sensors.cameraActive)
                    .frame(height: viewModel.closedSize.height)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, topRadius + 6)
                    .opacity(showsSensorDots ? 1 : 0)

                // Outline: also always present, so it grows with the shape instead of popping in.
                shape
                    .stroke(palette?.accent ?? .clear, lineWidth: 1)
                    .opacity(viewModel.isOpen && palette != nil ? 0.4 : 0)
            }
            // The ears sit outside the notch body, so widen by them.
            .frame(width: size.width + topRadius * 2, height: size.height)
            .shadow(color: .black.opacity(viewModel.isClosed ? 0 : 0.45), radius: 14, y: 6)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(duration: 0.5, bounce: 0.25), value: sensors.tintKey)
        .preferredColorScheme(.dark)
    }
}

/// Tiny glowing dots: amber for the mic, mint for the camera.
private struct SensorDots: View {
    let mic: Bool
    let camera: Bool

    var body: some View {
        HStack(spacing: 4) {
            if mic { dot(SensorPalette.mic.accent) }
            if camera { dot(SensorPalette.camera.accent) }
        }
    }

    private func dot(_ color: Color) -> some View {
        Circle()
            .fill(color)
            .frame(width: 6, height: 6)
            .shadow(color: color.opacity(0.9), radius: 3)
            .shadow(color: color.opacity(0.5), radius: 6)
            .transition(.scale.combined(with: .opacity))
    }
}

private extension AnyTransition {
    /// Content arrives a beat after the shape starts growing (fade, unblur, settle down from
    /// slightly smaller) and leaves almost instantly so the shape can close cleanly.
    static var contentReveal: AnyTransition {
        .asymmetric(
            insertion: .modifier(
                active: RevealModifier(progress: 0),
                identity: RevealModifier(progress: 1)
            )
            .animation(.spring(duration: 0.45, bounce: 0.15).delay(0.08)),
            removal: .opacity.animation(.easeOut(duration: 0.1))
        )
    }
}

private struct RevealModifier: ViewModifier {
    let progress: Double

    func body(content: Content) -> some View {
        content
            .opacity(progress)
            .blur(radius: (1 - progress) * 8)
            .scaleEffect(0.94 + 0.06 * progress, anchor: .top)
            .offset(y: (1 - progress) * -6)
    }
}

/// The hover glance: one header line and one row of live readouts, from the design.
private struct GlanceView: View {
    @ObservedObject var systemMonitor: SystemMonitor
    @ObservedObject var sensors: SensorMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if let summary = sensors.summary {
                    summary.font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                } else {
                    Text(Date.now, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                        .font(.system(size: 12, weight: .semibold))
                }
                Spacer(minLength: 8)
                if let battery = systemMonitor.battery {
                    Text("\(battery.isCharging ? "⚡ " : "")\(battery.percent)%")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.68))
                }
            }
            HStack(spacing: 16) {
                Text("CPU \(Int((systemMonitor.cpu * 100).rounded()))%")
                Text("Mem \(Self.gigabytes(systemMonitor.memory?.used))")
                Text("Net \(Self.rate(systemMonitor.network.downBytesPerSec))")
                Spacer(minLength: 0)
            }
            .font(.system(size: 11).monospacedDigit())
            .foregroundStyle(.white.opacity(0.72))
        }
        .foregroundStyle(.white)
        .onAppear { systemMonitor.refreshBattery() }
    }

    private static func gigabytes(_ bytes: UInt64?) -> String {
        guard let bytes else { return "–" }
        return String(format: "%.1f GB", Double(bytes) / 1_073_741_824)
    }

    private static func rate(_ bytesPerSecond: Double) -> String {
        switch bytesPerSecond {
        case ..<1_000: return "0 KB/s"
        case ..<1_000_000: return String(format: "%.0f KB/s", bytesPerSecond / 1_000)
        default: return String(format: "%.1f MB/s", bytesPerSecond / 1_000_000)
        }
    }
}

private struct OpenContentView: View {
    @ObservedObject var viewModel: NotchViewModel
    let systemMonitor: SystemMonitor
    @ObservedObject var sensors: SensorMonitor
    let notes: NoteStore
    let audio: AudioController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TabBar(selected: $viewModel.selectedTab, sensors: sensors) { tab in
                // Choosing a writing tab puts the caret straight in it.
                if tab == .notes || tab == .orbit { viewModel.focusRequest += 1 }
            }
            Group {
                switch viewModel.selectedTab {
                case .orbit: OrbitTab(viewModel: viewModel)
                case .notes: NotesTab(store: notes, viewModel: viewModel)
                case .audio: AudioTab(audio: audio)
                case .system: SystemTab(monitor: systemMonitor)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(.white)
    }
}

private struct TabBar: View {
    @Binding var selected: NotchTab
    @ObservedObject var sensors: SensorMonitor
    var onSelect: (NotchTab) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(NotchTab.allCases) { tab in
                Button {
                    withAnimation(.spring(duration: 0.3, bounce: 0.2)) { selected = tab }
                    onSelect(tab)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.symbol)
                        if selected == tab {
                            Text(tab.rawValue).transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading)))
                        }
                    }
                    .font(.system(size: 12, weight: .medium))
                    .fixedSize()
                    .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule().fill(selected == tab ? Color.white.opacity(0.16) : .clear)
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(selected == tab ? .white : .white.opacity(0.6))
                .help(tab.rawValue)
            }
            Spacer(minLength: 8)
            // Who is listening or watching replaces the date while it's happening.
            if let summary = sensors.summary {
                summary
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .layoutPriority(1)
                    .transition(.opacity)
            } else {
                Text(Date.now, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
    }
}

// MARK: Orbit (capture on top, today's quests below; wired up once Orbit's endpoints exist)

private struct OrbitTab: View {
    @ObservedObject var viewModel: NotchViewModel
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    TextField("Paste a link or type a note…", text: $text)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14))
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.08)))
                        .focused($focused)
                    Button(action: pasteFromClipboard) {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: 36, height: 36)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.12)))
                            .contentShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .help("Paste from clipboard")
                }
                Text("Orbit isn't connected yet, so nothing is saved.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
            }

            Placeholder(
                symbol: "checklist",
                title: "Today's quests",
                detail: "Orbit isn't connected yet. Today's quests will show here with tick-off."
            )
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .tileBackground()
        }
        // Focus only on an explicit request (tab click or hotkey), never on a hover-open:
        // grabbing focus there could make the panel key and pin the notch open.
        .onAppear(perform: focusIfRequested)
        .onChange(of: viewModel.focusRequest) { focusIfRequested() }
    }

    private func focusIfRequested() {
        guard viewModel.focusRequest != viewModel.handledFocusRequest else { return }
        viewModel.handledFocusRequest = viewModel.focusRequest
        focused = true
    }

    /// Reads the clipboard only on this explicit click (never in the background), and
    /// replaces the field with it. A copied link wins over plain text.
    private func pasteFromClipboard() {
        let board = NSPasteboard.general
        let url = (board.readObjects(forClasses: [NSURL.self]) as? [URL])?.first?.absoluteString
        guard let value = (url ?? board.string(forType: .string))?
            .trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return }
        text = value
        focused = true
    }
}

private struct NotesTab: View {
    @ObservedObject var store: NoteStore
    @ObservedObject var viewModel: NotchViewModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            NoteEditor(
                text: $store.text,
                shouldFocus: viewModel.focusRequest != viewModel.handledFocusRequest,
                didFocus: { viewModel.handledFocusRequest = viewModel.focusRequest }
            )
            if store.text.isEmpty {
                // Aligned with the text view's inset (6 + line fragment padding 5, 8).
                Text("Rough notes…")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.35))
                    .padding(.leading, 11)
                    .padding(.top, 8)
                    .allowsHitTesting(false)
            }
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

private struct Placeholder: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 22))
                .foregroundStyle(.white.opacity(0.5))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
