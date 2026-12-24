import AppKit
import SwiftUI

/// Owns the notch panel and decides when the glance opens and closes.
///
/// - Hover over the notch: the glance opens after a short hover-intent delay.
/// - Move the cursor away, or click elsewhere: it closes.
/// - Click the notch or the glance: it closes and the launcher opens (`onActivate`).
///
/// The only always-on pieces are the sensor listeners and these mouse monitors (mouse events
/// need no Accessibility permission). Sampling for the glance runs only while it is showing.
@MainActor
final class NotchController {
    private var geometry: NotchGeometry
    private let viewModel: NotchViewModel
    private let services: Services
    private var systemMonitor: SystemMonitor { services.systemMonitor }
    private var sensorMonitor: SensorMonitor { services.sensorMonitor }
    private let panel: NotchPanel

    private var monitors: [Any] = []
    private var hoverWork: DispatchWorkItem?

    /// Settings: hover opens the glance only while this is true.
    var glanceEnabled = true

    /// Called when the notch or glance is clicked: the app opens the launcher.
    var onActivate: (() -> Void)?

    /// Extra slack around the notch/glance shape so the cursor does not have to be pixel exact.
    private let hoverSlack: CGFloat = 8
    private let openDelay: TimeInterval = 0.12
    private let closeDelay: TimeInterval = 0.25

    /// The panel is the glance size plus room for the spring overshoot, shadow and glow.
    private var canvasSize: CGSize {
        CGSize(width: viewModel.glanceSize.width + 80, height: viewModel.glanceSize.height + 60)
    }

    init(services: Services) {
        self.services = services
        let screen = NotchGeometry.preferredScreen()!
        geometry = NotchGeometry(screen: screen)
        viewModel = NotchViewModel(closedSize: geometry.notchSize)

        panel = NotchPanel(frame: .zero)
        let host = NSHostingView(rootView: NotchView(viewModel: viewModel, systemMonitor: systemMonitor, sensors: sensorMonitor, claude: services.claude))
        host.sizingOptions = []
        panel.contentView = host
        reposition()
    }

    func show() {
        panel.orderFrontRegardless()
        sensorMonitor.start()
        services.claude.start()
        installMonitors()
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screenChanged() }
        }
    }

    /// Shows or hides the whole notch (Settings). Hidden, it also stops watching the mouse.
    func setVisible(_ visible: Bool) {
        if visible {
            guard !panel.isVisible else { return }
            panel.orderFrontRegardless()
            installMonitors()
        } else {
            close()
            monitors.forEach(NSEvent.removeMonitor)
            monitors.removeAll()
            panel.orderOut(nil)
        }
    }

    /// Turning the glance off while it is open closes it.
    func setGlanceEnabled(_ on: Bool) {
        glanceEnabled = on
        if !on { close() }
        guard panel.isVisible else { return }
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        installMonitors()
    }

    /// The closed pill swells once and settles (first-run card).
    func pulse() {
        guard viewModel.isClosed else { return }
        withAnimation(.spring(duration: 0.3, bounce: 0.35)) { viewModel.isPulsing = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
            withAnimation(.spring(duration: 0.4, bounce: 0.2)) { self?.viewModel.isPulsing = false }
        }
    }

    // MARK: Glance

    private func openGlance() {
        cancelHoverWork()
        guard viewModel.isClosed else { return }
        systemMonitor.retain()
        withAnimation(NotchViewModel.openAnimation) { viewModel.state = .glance }
        panel.ignoresMouseEvents = false
    }

    private func close() {
        cancelHoverWork()
        guard viewModel.isGlance else { return }
        systemMonitor.release()
        withAnimation(NotchViewModel.closeAnimation) { viewModel.state = .closed }
        updateMouseInteractivity(at: NSEvent.mouseLocation)
    }

    private func activate() {
        close()
        onActivate?()
    }

    // MARK: Mouse

    private func installMonitors() {
        // Glance off: no mouse tracking at all. The panel lets every click through, and one global monitor
        // for mouse-down (clicks only, no movement) opens the launcher when the notch itself is clicked.
        guard glanceEnabled else {
            panel.ignoresMouseEvents = true
            if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.closedHotRect.contains(NSEvent.mouseLocation) else { return }
                    self.onActivate?()
                }
            }) { monitors.append(m) }
            return
        }
        let mouseEvents: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]

        // Global monitors see events going to other apps. Mouse events need no
        // Accessibility permission (only global key monitoring does).
        if let m = NSEvent.addGlobalMonitorForEvents(matching: mouseEvents, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseMoved(to: NSEvent.mouseLocation) }
        }) { monitors.append(m) }

        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.clickedOutside(at: NSEvent.mouseLocation) }
        }) { monitors.append(m) }

        // Local monitors see events delivered to our own panel.
        if let m = NSEvent.addLocalMonitorForEvents(matching: mouseEvents, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.mouseMoved(to: NSEvent.mouseLocation) }
            return event
        }) { monitors.append(m) }

        if let m = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, event.window === self.panel, self.currentHotRect.contains(NSEvent.mouseLocation) else { return }
                self.activate()
            }
            return event
        }) { monitors.append(m) }
    }

    private func mouseMoved(to point: CGPoint) {
        updateMouseInteractivity(at: point)

        if viewModel.isGlance {
            if glanceHotRect.contains(point) {
                cancelHoverWork()
            } else {
                schedule(after: closeDelay) { [weak self] in self?.close() }
            }
        } else if glanceEnabled, closedHotRect.contains(point) {
            if hoverWork == nil {
                schedule(after: openDelay) { [weak self] in self?.openGlance() }
            }
        } else {
            cancelHoverWork()
        }
    }

    private func clickedOutside(at point: CGPoint) {
        guard viewModel.isGlance, !glanceHotRect.contains(point) else { return }
        close()
    }

    /// The panel only takes clicks when the cursor is over the notch shape;
    /// everywhere else clicks fall through to the menu bar and apps beneath.
    private func updateMouseInteractivity(at point: CGPoint) {
        let interactive = currentHotRect.contains(point)
        if panel.ignoresMouseEvents == interactive {
            panel.ignoresMouseEvents = !interactive
        }
    }

    private func schedule(after delay: TimeInterval, _ action: @escaping @MainActor () -> Void) {
        cancelHoverWork()
        let work = DispatchWorkItem { MainActor.assumeIsolated { action() } }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func cancelHoverWork() {
        hoverWork?.cancel()
        hoverWork = nil
    }

    // MARK: Geometry

    private var closedHotRect: CGRect {
        geometry.topCenteredFrame(size: viewModel.closedSize).insetBy(dx: -hoverSlack, dy: -hoverSlack)
    }

    private var glanceHotRect: CGRect {
        geometry.topCenteredFrame(size: viewModel.glanceSize).insetBy(dx: -hoverSlack, dy: -hoverSlack)
    }

    private var currentHotRect: CGRect { viewModel.isGlance ? glanceHotRect : closedHotRect }

    private func reposition() {
        panel.setFrame(geometry.topCenteredFrame(size: canvasSize), display: true)
    }

    private func screenChanged() {
        guard let screen = NotchGeometry.preferredScreen() else { return }
        geometry = NotchGeometry(screen: screen)
        viewModel.closedSize = geometry.notchSize
        reposition()
    }
}
