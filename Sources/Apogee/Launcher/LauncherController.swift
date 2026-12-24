import AppKit
import Combine
import ApogeeCore
import SwiftUI

/// Owns the launcher panel: where it appears, which keys it handles, and when it closes.
///
/// Keys: ↑↓ move, ↵ runs, ⌘↵ runs the secondary action, Esc closes.
/// Dismiss: Esc, the hotkey again, a click outside, or the panel losing focus.
/// Monitors only exist while the panel is open, so there is no idle cost.
@MainActor
final class LauncherController {
    private let model: SearchViewModel
    private let presentation = LauncherPresentation()
    private let panel = LauncherPanel()
    private var eventMonitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var cancellables: Set<AnyCancellable> = []

    /// The app that had focus when the panel opened, so it can be returned to if needed.
    private(set) var previousApp: NSRunningApplication?

    var onWillOpen: (() -> Void)?
    var onDidClose: (() -> Void)?
    /// Seconds the last query is kept (from settings). 0 or nil turns the memory off.
    var rememberFor: () -> TimeInterval = { 0 }
    private var memory = QueryMemory()

    var isOpen: Bool { panel.isVisible }

    init(providers: [any SearchProvider], sensors: SensorMonitor, claude: ClaudeMonitor, monitor: SystemMonitor, prefs: SettingsModel) {
        model = SearchViewModel(providers: providers)
        model.onDismiss = { [weak self] in self?.close() }

        let host = NSHostingView(rootView: LauncherView(model: model, presentation: presentation, sensors: sensors, claude: claude, monitor: monitor, prefs: prefs))
        host.sizingOptions = []
        panel.contentView = host

        // Grow and shrink with the results, keeping the top edge fixed.
        model.$results
            .map { [model] results in
                LauncherMetrics.height(for: results, noMatches: SearchViewModel.isNoMatch(query: model.query, results: results))
            }
            .removeDuplicates()
            .sink { [weak self] height in self?.resize(toHeight: height) }
            .store(in: &cancellables)
    }

    func toggle() { isOpen ? close() : open() }

    /// Live data changed under the panel (headphones connected, processes loaded).
    func refreshResults() {
        guard isOpen else { return }
        model.refresh(keepSelection: true)
    }

    func open() {
        guard !isOpen || closing != nil else { return }
        finishClose()   // a reopen during the 90 ms fade starts clean
        onWillOpen?()
        previousApp = NSWorkspace.shared.frontmostApplication
        model.reset()
        // Bring back the last query if it was left recently, selected so typing replaces it.
        let recalled = memory.recall(within: rememberFor())
        if let recalled { model.query = recalled }

        let screen = screenUnderCursor()
        let height = LauncherMetrics.height(for: model.results, noMatches: model.hasNoMatches)
        let width = LauncherMetrics.width
        let top = screen.frame.maxY - screen.frame.height * 0.2
        panel.setFrame(NSRect(x: screen.frame.midX - width / 2, y: top - height, width: width, height: height), display: false)

        presentation.phase = .entering
        panel.makeKeyAndOrderFront(nil)
        presentation.focusTick += 1
        DispatchQueue.main.async { [presentation] in presentation.phase = .shown }
        installMonitors()
        if recalled != nil { selectFieldText() }
    }

    func close() {
        guard isOpen, closing == nil else { return }
        removeMonitors()
        // Keep the query unless an action that finished the task (an app launch) ran.
        if model.queryShouldSurvive { memory.remember(model.query) } else { memory.forget() }
        // Close is a faster fade than open (90 ms), so it never feels stuck.
        presentation.phase = .leaving
        let work = DispatchWorkItem { [weak self] in self?.finishClose() }
        closing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (LauncherPresentation.reduceMotion ? 0.06 : 0.09), execute: work)
        onDidClose?()
    }

    private var closing: DispatchWorkItem?

    private func finishClose() {
        guard let work = closing else { return }
        work.cancel()
        closing = nil
        panel.orderOut(nil)
        model.reset()
    }

    /// SwiftUI hands the field focus a moment after the panel appears; select once it has.
    private func selectFieldText() {
        for delay in [0.03, 0.12] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.isOpen, let text = self.panel.firstResponder as? NSText else { return }
                text.selectAll(nil)
            }
        }
    }

    // MARK: Layout

    private func screenUnderCursor() -> NSScreen {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private func resize(toHeight height: CGFloat) {
        guard panel.isVisible else { return }
        var frame = panel.frame
        frame.origin.y += frame.height - height
        frame.size.height = height
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    // MARK: Events

    private func installMonitors() {
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            return MainActor.assumeIsolated { self.handleKey(event) ? nil : event }
        }) { eventMonitors.append(m) }

        // Clicks in other apps. Clicks inside our own panel never reach a global monitor.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }) { eventMonitors.append(m) }

        observers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        })
    }

    private func removeMonitors() {
        eventMonitors.forEach(NSEvent.removeMonitor)
        observers.forEach(NotificationCenter.default.removeObserver)
        eventMonitors.removeAll()
        observers.removeAll()
    }

    /// Returns true when the key was handled and should not reach the text field.
    private func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        switch event.keyCode {
        case 53: close(); return true                                   // Esc
        // A held key skips the highlight's 70 ms slide, so scrolling a long list keeps up.
        case 125: presentation.slide = !event.isARepeat; model.moveDown(); return true   // ↓
        case 126: presentation.slide = !event.isARepeat; model.moveUp(); return true     // ↑
        case 123: return model.adjust(by: -1)                           // ← (only on a slider row)
        case 124: return model.adjust(by: 1)                            // →
        case 36, 76:                                                    // Return, Enter
            if flags.contains(.option) { model.runAlternate() }
            else if flags.contains(.command) { model.runSecondary() }
            else { model.runPrimary() }
            return true
        default: return false
        }
    }
}
