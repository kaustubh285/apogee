import AppKit
import SwiftUI

/// The first-run card from the design: the notch pulses once, then a small card explains the
/// three things to know. No window, no permissions. It shows once (remembered in UserDefaults),
/// and can be reopened from the menu bar icon.
@MainActor
final class WelcomeController {
    private static let seenKey = "welcomeShown"
    private let panel = LauncherPanel()
    private let presentation = LauncherPresentation()
    private var eventMonitors: [Any] = []
    private var observers: [NSObjectProtocol] = []

    /// Called just before the card appears, so the notch can pulse first.
    var onPulse: (() -> Void)?

    var isOpen: Bool { panel.isVisible }
    static var hasBeenShown: Bool { UserDefaults.standard.bool(forKey: seenKey) }

    init(hotkeyLabel: @escaping () -> String) {
        let host = NSHostingView(rootView: WelcomeView(presentation: presentation, hotkeyLabel: hotkeyLabel))
        host.sizingOptions = []
        panel.contentView = host
    }

    /// Shows the card on first run only. Safe to call at every launch.
    func showIfFirstRun() {
        guard !Self.hasBeenShown else { return }
        // Let the app settle, pulse the notch once, then unfold the card.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.onPulse?()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { self?.show() }
        }
    }

    func show() {
        guard !isOpen else { return }
        UserDefaults.standard.set(true, forKey: Self.seenKey)

        let point = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
        let size = WelcomeView.size
        let top = screen.frame.maxY - screen.frame.height * 0.2
        panel.setFrame(NSRect(x: screen.frame.midX - size.width / 2, y: top - size.height, width: size.width, height: size.height), display: false)

        presentation.isShown = false
        panel.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { [presentation] in presentation.isShown = true }
        installMonitors()
    }

    func close() {
        guard isOpen else { return }
        eventMonitors.forEach(NSEvent.removeMonitor)
        observers.forEach(NotificationCenter.default.removeObserver)
        eventMonitors.removeAll()
        observers.removeAll()
        presentation.isShown = false
        panel.orderOut(nil)
    }

    private func installMonitors() {
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard let self, event.window === self.panel, [53, 36, 76].contains(event.keyCode) else { return event } // esc, return, enter
            MainActor.assumeIsolated { self.close() }
            return nil
        }) { eventMonitors.append(m) }

        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }) { eventMonitors.append(m) }

        // Clicking the card itself also dismisses it.
        if let m = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            MainActor.assumeIsolated { self.close() }
            return event
        }) { eventMonitors.append(m) }

        observers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        })
    }
}

struct WelcomeView: View {
    static let size = CGSize(width: 520, height: 200)

    @ObservedObject var presentation: LauncherPresentation
    let hotkeyLabel: () -> String
    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                NotchGlyph()
                    .stroke(LauncherTheme.text, style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
                    .frame(width: 26, height: 20)
                Text("Apogee is running")
                    .font(.system(size: 20, weight: .semibold))
            }
            VStack(alignment: .leading, spacing: 8) {
                line(hotkeyLabel(), "Open the launcher from anywhere")
                line("Hover", "Glance at the top of the screen")
                line("Type", "Apps, math, units, currency, settings")
            }
            Text("Shown once. Press ↵ or esc to dismiss. Reopen from the menu bar icon.")
                .font(.system(size: 12))
                .foregroundStyle(LauncherTheme.text3)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 24)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(WelcomeMaterial())
        .clipShape(RoundedRectangle(cornerRadius: LauncherMetrics.corner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: LauncherMetrics.corner, style: .continuous)
            .strokeBorder(LauncherTheme.border, lineWidth: 1))
        .foregroundStyle(LauncherTheme.text)
        .opacity(presentation.isShown ? 1 : 0)
        .scaleEffect(x: presentation.isShown || reduceMotion ? 1 : 0.8,
                     y: presentation.isShown || reduceMotion ? 1 : 0.7, anchor: .top)
        .animation(.easeOut(duration: reduceMotion ? 0.06 : 0.14), value: presentation.isShown)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func line(_ key: String, _ text: String) -> some View {
        HStack(spacing: 10) {
            Text(key)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 6)
                .frame(minWidth: 44, minHeight: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(LauncherTheme.chip))
            Text(text)
                .font(.system(size: 14))
                .foregroundStyle(LauncherTheme.text2)
        }
    }
}

/// The notch silhouette, shared with the menu bar icon's drawing.
private struct NotchGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 18, sy = rect.height / 13
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy) }
        let k: CGFloat = 0.5523 * 4
        var path = Path()
        path.move(to: p(2, 1.5))
        path.addLine(to: p(16, 1.5))
        path.addLine(to: p(16, 6.5))
        path.addCurve(to: p(12, 10.5), control1: p(16, 6.5 + k), control2: p(12 + k, 10.5))
        path.addLine(to: p(6, 10.5))
        path.addCurve(to: p(2, 6.5), control1: p(6 - k, 10.5), control2: p(2, 6.5 + k))
        path.closeSubpath()
        return path
    }
}

private struct WelcomeMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
