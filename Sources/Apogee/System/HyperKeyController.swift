import AppKit
import ApogeeCore
import ApplicationServices

/// State shared with the event tap's callback. The tap runs on the main run loop, so it is only touched there.
private final class TapContext: @unchecked Sendable {
    var machine: HyperKeyMachine
    var tap: CFMachPort?
    init(includesShift: Bool) { machine = HyperKeyMachine(includesShift: includesShift) }
}

/// Runs for every key event while the Hyper key is on, so it does as little as possible: it reads the key code,
/// and only the Hyper key itself is swallowed. Nothing is logged, stored or sent.
private func hyperTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let context = Unmanaged<TapContext>.fromOpaque(refcon).takeUnretainedValue()
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
        // macOS switched the tap off (it was too slow, or secure input started). A key-up may have been missed.
        context.machine.reset()
        if let tap = context.tap { CGEvent.tapEnable(tap: tap, enable: true) }
        return Unmanaged.passUnretained(event)
    case .keyDown, .keyUp:
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        switch context.machine.handle(keyCode: code, isDown: type == .keyDown) {
        case .pass: return Unmanaged.passUnretained(event)
        case .swallow: return nil
        case .addFlags(let flags):
            event.flags = CGEventFlags(rawValue: event.flags.rawValue | flags)
            return Unmanaged.passUnretained(event)
        }
    default:
        return Unmanaged.passUnretained(event)
    }
}

/// Caps Lock as a Hyper key (⌘⌃⌥⇧ held together), as in Raycast. Two parts:
/// 1. `hidutil` remaps Caps Lock to F18 (system level, no permission, and no Caps Lock delay or light).
/// 2. An event tap adds the modifiers to whatever key is pressed while F18 is held. That needs Accessibility.
/// The remap is only made once the tap is running, so Caps Lock is never left dead, and it is removed on quit.
@MainActor
final class HyperKeyController: ObservableObject {
    enum Status: Equatable { case off, needsPermission, active }

    @Published private(set) var status: Status = .off

    private var context: TapContext?
    private var source: CFRunLoopSource?
    private var trustObserver: NSObjectProtocol?
    private var retryWork: DispatchWorkItem?
    private var promptedThisRun = false
    private var reconciled = false
    private var wantsEnabled = false
    private var includesShift = true

    /// Puts the settings into effect. Cheap, called on every settings change.
    func apply(enabled: Bool, includesShift: Bool) {
        self.includesShift = includesShift
        context?.machine.includesShift = includesShift
        wantsEnabled = enabled
        if !enabled {
            if !reconciled { reconciled = true; if Self.currentMappings().contains(where: HIDRemap.isHyper) { Self.setMappings(HIDRemap.removingHyper(from: Self.currentMappings())) } }
            teardown()
            return
        }
        reconciled = true
        guard context == nil else { return }
        install()
    }

    /// Switches everything off and gives Caps Lock back. Safe to call more than once.
    func teardown() {
        retryWork?.cancel()
        if let observer = trustObserver { DistributedNotificationCenter.default().removeObserver(observer); trustObserver = nil }
        if context != nil {
            let current = Self.currentMappings()
            if HIDRemap.hasHyper(current) { Self.setMappings(HIDRemap.removingHyper(from: current)) }
        }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap = context?.tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        source = nil
        context = nil
        promptedThisRun = false
        status = .off
    }

    // MARK: Installing

    private func install() {
        guard AXIsProcessTrusted() else { waitForPermission(); return }
        let context = TapContext(includesShift: includesShift)
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: CGEventMask(mask), callback: hyperTapCallback,
                                          userInfo: Unmanaged.passUnretained(context).toOpaque()) else {
            waitForPermission()
            return
        }
        context.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.context = context
        self.source = source
        // Only now is Caps Lock remapped, so it is never dead without something listening for F18.
        Self.setMappings(HIDRemap.addingHyper(to: Self.currentMappings()))
        status = .active
    }

    /// Asks for Accessibility once per run, then retries when macOS says the permission changed (no polling).
    private func waitForPermission() {
        status = .needsPermission
        if !promptedThisRun {
            promptedThisRun = true
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }
        guard trustObserver == nil else { return }
        trustObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.accessibility.api"), object: nil, queue: .main) { [weak self] _ in
            // The notification can arrive just before the permission is readable: look again shortly.
            MainActor.assumeIsolated { self?.retryAfterPermissionChange() }
        }
    }

    private func retryAfterPermissionChange() {
        retryWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.wantsEnabled, self.context == nil else { return }
                self.install()
            }
        }
        retryWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    /// Re-checks right away (the Settings window calls this when it opens or you come back from System Settings).
    func recheck() {
        guard wantsEnabled, context == nil else { return }
        install()
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: hidutil

    private static func currentMappings() -> [HIDRemap.Mapping] {
        guard let output = run(["property", "--get", "UserKeyMapping"]) else { return [] }
        return HIDRemap.parse(output)
    }

    private static func setMappings(_ mappings: [HIDRemap.Mapping]) {
        _ = run(["property", "--set", HIDRemap.setArgument(mappings)])
    }

    /// `hidutil` is run by absolute path with fixed arguments.
    private static func run(_ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
