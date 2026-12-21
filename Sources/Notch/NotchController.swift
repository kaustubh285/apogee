import AppKit
import SwiftUI

/// Owns the panel and decides when the notch opens and closes.
///
/// Behavior:
/// - Hover over the notch: the glance opens after a short hover-intent delay.
/// - Click the notch or the glance: the full tabbed panel.
/// - Move the cursor away: closes, unless it was opened from the menu ("pinned").
/// - Opened from the menu bar item: pinned and focused for typing.
/// - Escape or a click outside: closes.
@MainActor
final class NotchController {
    private var geometry: NotchGeometry
    private let viewModel: NotchViewModel
    private let services: Services
    private var systemMonitor: SystemMonitor { services.systemMonitor }
    private var sensorMonitor: SensorMonitor { services.sensorMonitor }
    private var noteStore: NoteStore { services.noteStore }
    private var audioController: AudioController { services.audioController }
    private let panel: NotchPanel

    private var monitors: [Any] = []
    private var hoverWork: DispatchWorkItem?
    private var pinned = false

    /// Extra slack around the notch/open shape so the cursor does not have to be pixel exact.
    private let hoverSlack: CGFloat = 8
    private let openDelay: TimeInterval = 0.12
    private let closeDelay: TimeInterval = 0.25

    /// The panel is the open size plus room for the spring overshoot, shadow and glow.
    private var canvasSize: CGSize {
        CGSize(width: viewModel.openSize.width + 80, height: viewModel.openSize.height + 60)
    }

    init(services: Services) {
        self.services = services
        let screen = NotchGeometry.preferredScreen()!
        geometry = NotchGeometry(screen: screen)
        viewModel = NotchViewModel(closedSize: geometry.notchSize)

        panel = NotchPanel(frame: .zero)
        let host = NSHostingView(rootView: NotchView(viewModel: viewModel, systemMonitor: systemMonitor, sensors: sensorMonitor, notes: noteStore, audio: audioController))
        host.sizingOptions = []
        panel.contentView = host
        reposition()
    }

    func show() {
        panel.orderFrontRegardless()
        systemMonitor.start()
        sensorMonitor.start()
        audioController.start()
        installMonitors()
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screenChanged() }
        }
    }

    // MARK: Open / close

    /// The closed pill swells once and settles (first-run card).
    func pulse() {
        guard viewModel.isClosed else { return }
        withAnimation(.spring(duration: 0.3, bounce: 0.35)) { viewModel.isPulsing = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
            withAnimation(.spring(duration: 0.4, bounce: 0.2)) { self?.viewModel.isPulsing = false }
        }
    }

    /// Menu bar "Open Notch": the full panel, pinned and focused for typing. (⌥Space belongs to the launcher.)
    func toggleFromHotKey() {
        if viewModel.isOpen {
            close()
        } else {
            pinned = true
            open()
            NSApp.activate()
            panel.makeKey()
            // Focuses the text input of the current tab (Orbit capture field or Notes).
            viewModel.focusRequest += 1
        }
    }

    private func open() { setState(.open) }
    private func openGlance() { setState(.glance) }

    private func setState(_ state: NotchViewModel.State) {
        cancelHoverWork()
        guard viewModel.state != state else { return }
        withAnimation(NotchViewModel.openAnimation) { viewModel.state = state }
        panel.ignoresMouseEvents = false
    }

    private func close() {
        cancelHoverWork()
        noteStore.saveNow()
        // Pending focus requests expire with the session, so a later hover-open never grabs focus.
        viewModel.handledFocusRequest = viewModel.focusRequest
        pinned = false
        guard !viewModel.isClosed else { return }
        withAnimation(NotchViewModel.closeAnimation) { viewModel.state = .closed }
        if panel.isKeyWindow { panel.resignKey() }
        updateMouseInteractivity(at: NSEvent.mouseLocation)
    }

    // MARK: Mouse and keyboard

    private func installMonitors() {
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
                guard let self else { return }
                // A click on the closed notch opens it immediately (no hover delay).
                if !self.viewModel.isOpen, self.currentHotRect.contains(NSEvent.mouseLocation) { self.open() }
            }
            return event
        }) { monitors.append(m) }

        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            // Only when the notch itself is key, so Esc in the launcher is left to the launcher.
            if event.keyCode == 53, event.window === self?.panel { // Escape
                MainActor.assumeIsolated { self?.close() }
                return nil
            }
            return event
        }) { monitors.append(m) }
    }

    private func mouseMoved(to point: CGPoint) {
        updateMouseInteractivity(at: point)

        switch viewModel.state {
        case .open:
            // Typing (panel is key) keeps it open like the menu item does; Esc or a click outside closes.
            if openHotRect.contains(point) || pinned || panel.isKeyWindow {
                cancelHoverWork()
            } else {
                schedule(after: closeDelay) { [weak self] in self?.close() }
            }
        case .glance:
            if glanceHotRect.contains(point) {
                cancelHoverWork()
            } else {
                schedule(after: closeDelay) { [weak self] in self?.close() }
            }
        case .closed:
            if closedHotRect.contains(point) {
                if hoverWork == nil {
                    schedule(after: openDelay) { [weak self] in self?.openGlance() }
                }
            } else {
                cancelHoverWork()
            }
        }
    }

    private func clickedOutside(at point: CGPoint) {
        guard !viewModel.isClosed, !currentHotRect.contains(point) else { return }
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

    private var currentHotRect: CGRect {
        switch viewModel.state {
        case .closed: closedHotRect
        case .glance: glanceHotRect
        case .open: openHotRect
        }
    }

    private var openHotRect: CGRect {
        geometry.topCenteredFrame(size: viewModel.openSize).insetBy(dx: -hoverSlack, dy: -hoverSlack)
    }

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
