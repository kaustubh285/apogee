import AppKit
import SwiftUI

/// The ambient notch: the closed pill (with mic and camera dots while they are live) and the
/// hover glance. Everything you type lives in the launcher.
struct NotchView: View {
    @ObservedObject var viewModel: NotchViewModel
    let systemMonitor: SystemMonitor
    @ObservedObject var sensors: SensorMonitor
    @ObservedObject var claude: ClaudeMonitor

    private var topRadius: CGFloat { viewModel.isGlance ? 10 : 6 }
    private var bottomRadius: CGFloat { viewModel.isGlance ? 22 : 10 }

    /// Width of each "wing" the closed notch grows while the mic or camera is live. Pixels
    /// behind the physical cutout don't exist, so the indicator dots need visible room beside it.
    static let sensorWing: CGFloat = 22

    private var showsSpark: Bool { viewModel.isClosed && claude.attentionSession != nil }
    private var showsSensorDots: Bool { viewModel.isClosed && sensors.isActive }
    private var showsWings: Bool { showsSensorDots || showsSpark }

    private var size: CGSize {
        var size = viewModel.currentSize
        if showsWings { size.width += Self.sensorWing * 2 }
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

                    // Glance wash: the signal color fading out from the top. Always in the
                    // hierarchy (only color and opacity change): a view inserted mid-animation
                    // would jump straight to its final layout.
                    Rectangle()
                        .fill(palette?.accent ?? .black)
                        .mask(LinearGradient(stops: [.init(color: .white.opacity(0.18), location: 0), .init(color: .clear, location: 0.7)],
                                             startPoint: .top, endPoint: .bottom))
                        .opacity(viewModel.isGlance && palette != nil ? 1 : 0)

                    if viewModel.isGlance {
                        GlanceView(systemMonitor: systemMonitor, sensors: sensors, claude: claude)
                            .padding(.top, viewModel.closedSize.height + 2)
                            .padding(.horizontal, topRadius + 8)
                            .frame(width: viewModel.glanceSize.width + topRadius * 2, height: viewModel.glanceSize.height, alignment: .top)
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

                // The Claude spark in the left wing: hardware is a dot, Claude is a spark.
                NotchSpark(key: claude.attentionSession.map { $0.id + $0.state.rawValue } ?? "")
                    .frame(height: viewModel.closedSize.height)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, topRadius + 6)
                    .opacity(showsSpark ? 1 : 0)
            }
            // The ears sit outside the notch body, so widen by them.
            .frame(width: size.width + topRadius * 2, height: size.height)
            .shadow(color: .black.opacity(viewModel.isClosed ? 0 : 0.45), radius: 14, y: 6)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(duration: 0.5, bounce: 0.25), value: sensors.tintKey)
        .animation(.spring(duration: 0.5, bounce: 0.25), value: showsSpark)
        .preferredColorScheme(.dark)
    }
}

/// The clay spark. It breathes slowly twice when it appears or changes, then holds still.
private struct NotchSpark: View {
    let key: String
    @State private var tick = 0

    var body: some View {
        ClaudeSpark()
            .fill(LauncherTheme.clay)
            .frame(width: 11, height: 11)
            .shadow(color: LauncherTheme.clay.opacity(0.8), radius: 3)
            .shadow(color: LauncherTheme.clay.opacity(0.4), radius: 6)
            .keyframeAnimator(initialValue: 1.0, trigger: tick) { view, scale in
                view.scaleEffect(scale)
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(LauncherPresentation.reduceMotion ? 1.0 : 1.3, duration: 0.9)
                    CubicKeyframe(1.0, duration: 0.9)
                    CubicKeyframe(LauncherPresentation.reduceMotion ? 1.0 : 1.3, duration: 0.9)
                    CubicKeyframe(1.0, duration: 0.9)
                }
            }
            .onAppear { tick += 1 }
            .onChange(of: key) { _, _ in tick += 1 }
            .accessibilityLabel("Claude needs you")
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
    @ObservedObject var claude: ClaudeMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if let summary = sensors.summary {
                    summary.font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                } else if let line = claude.attentionLine {
                    // The one-line ask, in clay. Verbatim: it comes from a session, never markup.
                    Text(verbatim: "✦ " + line)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(LauncherTheme.clay)
                        .lineLimit(1).truncationMode(.tail)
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
                Text("CPU \(systemMonitor.hasRates ? "\(Int((systemMonitor.cpu * 100).rounded()))%" : "–")")
                Text("Mem \(Self.gigabytes(systemMonitor.memory?.used))")
                Text("Net \(systemMonitor.hasRates ? Self.rate(systemMonitor.network.downBytesPerSec) : "–")")
                Spacer(minLength: 0)
            }
            .font(.system(size: 11).monospacedDigit())
            .foregroundStyle(.white.opacity(0.72))
        }
        .foregroundStyle(.white)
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
