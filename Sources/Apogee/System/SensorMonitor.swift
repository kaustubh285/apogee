import AppKit
import CoreAudio
import CoreMediaIO

/// Tracks whether the microphone or camera is in use, event-driven (no polling).
///
/// - Microphone: Core Audio process objects (macOS 14.2+) say exactly which processes are
///   recording. On older systems it falls back to "an input device is running somewhere".
/// - Camera: CoreMediaIO only exposes that a camera is running, not which app is using it,
///   so the camera is reported without attribution rather than guessed.
@MainActor
final class SensorMonitor: ObservableObject {
    struct AppUse: Identifiable, Equatable {
        let id: String
        let name: String
    }

    @Published private(set) var micApps: [AppUse] = []
    @Published private(set) var micActive = false
    @Published private(set) var cameraActive = false

    var isActive: Bool { micActive || cameraActive }

    /// Background listening that the macOS privacy indicator also ignores.
    private static let ignoredBundlePrefixes = [
        "com.apple.corespeech", "com.apple.CoreSpeech", "com.apple.siri", "com.apple.assistant",
        "com.apple.voicetrigger", "com.apple.SpeechRecognitionCore",
    ]

    private let systemObject = AudioObjectID(kAudioObjectSystemObject)
    private let listenerQueue = DispatchQueue.main
    private var audioListeners: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private var processListenerIDs: Set<AudioObjectID> = []
    private var cameraListenerIDs: Set<CMIOObjectID> = []
    private var recomputeWork: DispatchWorkItem?

    /// Off, it stops reading who is using the mic or camera and reports both as idle. The property listeners
    /// stay registered (they cannot all be removed) but do nothing.
    private(set) var isEnabled = true

    func setEnabled(_ on: Bool) {
        guard on != isEnabled else { return }
        isEnabled = on
        recompute()
    }

    func start() {
        // Audio: process list changes, device list changes, and per-device "running somewhere".
        listenAudio(systemObject, kAudioHardwarePropertyDevices) { $0.attachInputDeviceListeners(); $0.scheduleRecompute() }
        if #available(macOS 14.2, *) {
            listenAudio(systemObject, kAudioHardwarePropertyProcessObjectList) { $0.attachProcessListeners(); $0.scheduleRecompute() }
            attachProcessListeners()
        }
        attachInputDeviceListeners()

        // Camera: device list changes and per-device "running somewhere".
        var devicesAddress = cmioAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
        CMIOObjectAddPropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject), &devicesAddress, listenerQueue) { [weak self] _, _ in
            MainActor.assumeIsolated {
                self?.attachCameraListeners()
                self?.scheduleRecompute()
            }
        }
        attachCameraListeners()

        recompute()
    }

    // MARK: Listener registration

    private func listenAudio(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ action: @escaping @MainActor (SensorMonitor) -> Void) {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                action(self)
            }
        }
        if AudioObjectAddPropertyListenerBlock(object, &address, listenerQueue, block) == noErr {
            audioListeners.append((object, address, block))
        }
    }

    private var inputDeviceListenerIDs: Set<AudioObjectID> = []

    private func attachInputDeviceListeners() {
        for device in audioObjects(systemObject, kAudioHardwarePropertyDevices) where hasInput(device) {
            guard inputDeviceListenerIDs.insert(device).inserted else { continue }
            listenAudio(device, kAudioDevicePropertyDeviceIsRunningSomewhere) { $0.scheduleRecompute() }
        }
    }

    @available(macOS 14.2, *)
    private func attachProcessListeners() {
        let current = Set(audioObjects(systemObject, kAudioHardwarePropertyProcessObjectList))

        // Forget processes that have gone away, so bookkeeping doesn't grow for the app's lifetime.
        let stale = processListenerIDs.subtracting(current)
        if !stale.isEmpty {
            for (object, address, block) in audioListeners where stale.contains(object) {
                var address = address
                AudioObjectRemovePropertyListenerBlock(object, &address, listenerQueue, block)
            }
            audioListeners.removeAll { stale.contains($0.0) }
            processListenerIDs.subtract(stale)
        }

        for process in current {
            guard processListenerIDs.insert(process).inserted else { continue }
            listenAudio(process, kAudioProcessPropertyIsRunningInput) { $0.scheduleRecompute() }
        }
    }

    private func attachCameraListeners() {
        for camera in cameraDevices() {
            guard cameraListenerIDs.insert(camera).inserted else { continue }
            var address = cmioAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
            CMIOObjectAddPropertyListenerBlock(camera, &address, listenerQueue) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.scheduleRecompute() }
            }
        }
    }

    // MARK: State

    /// Apps often open and close the input in quick bursts; settle briefly before updating.
    private func scheduleRecompute() {
        recomputeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.recompute() } }
        recomputeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private func recompute() {
        guard isEnabled else {
            micApps = []; micActive = false; cameraActive = false
            return
        }
        let apps: [AppUse]
        let mic: Bool
        if #available(macOS 14.2, *) {
            apps = micProcesses()
            mic = !apps.isEmpty
        } else {
            apps = []
            mic = audioObjects(systemObject, kAudioHardwarePropertyDevices)
                .contains { hasInput($0) && audioUInt32($0, kAudioDevicePropertyDeviceIsRunningSomewhere) == 1 }
        }
        let camera = cameraDevices().contains { cameraIsRunning($0) }

        if apps != micApps { micApps = apps }
        if mic != micActive { micActive = mic }
        if camera != cameraActive { cameraActive = camera }
    }

    @available(macOS 14.2, *)
    private func micProcesses() -> [AppUse] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        var seen: [String: AppUse] = [:]
        for process in audioObjects(systemObject, kAudioHardwarePropertyProcessObjectList) {
            guard audioUInt32(process, kAudioProcessPropertyIsRunningInput) == 1 else { continue }
            var pid: pid_t = -1
            readAudio(process, kAudioProcessPropertyPID, &pid)
            guard pid > 0, pid != ownPID else { continue }
            let bundleID = audioString(process, kAudioProcessPropertyBundleID) ?? ""
            if Self.ignoredBundlePrefixes.contains(where: { bundleID.hasPrefix($0) }) { continue }
            let app = Self.owningApp(pid: pid, bundleID: bundleID)
            seen[app.id] = app
        }
        return seen.values.sorted { $0.name < $1.name }
    }

    /// Maps helper processes (e.g. com.google.Chrome.helper) to their parent app by bundle ID prefix.
    private static func owningApp(pid: pid_t, bundleID: String) -> AppUse {
        if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular {
            return AppUse(id: app.bundleIdentifier ?? "\(pid)", name: app.localizedName ?? bundleID)
        }
        if !bundleID.isEmpty,
           let parent = NSWorkspace.shared.runningApplications.first(where: {
               $0.activationPolicy == .regular && ($0.bundleIdentifier.map { bundleID.hasPrefix($0) } ?? false)
           }) {
            return AppUse(id: parent.bundleIdentifier ?? bundleID, name: parent.localizedName ?? bundleID)
        }
        if let app = NSRunningApplication(processIdentifier: pid) {
            return AppUse(id: app.bundleIdentifier ?? "\(pid)", name: app.localizedName ?? bundleID)
        }
        let name = bundleID.split(separator: ".").last.map(String.init) ?? "pid \(pid)"
        return AppUse(id: bundleID.isEmpty ? "\(pid)" : bundleID, name: name)
    }

    // MARK: Core Audio helpers

    private func audioObjects(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private func hasInput(_ device: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr && size > 0
    }

    @discardableResult
    private func readAudio<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ value: inout T) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, UnsafeMutableRawPointer(pointer)) == noErr
        }
    }

    private func audioUInt32(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32 {
        var value: UInt32 = 0
        readAudio(object, selector, &value)
        return value
    }

    private func audioString(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var value: Unmanaged<CFString>?
        guard readAudio(object, selector, &value), let string = value?.takeRetainedValue() else { return nil }
        return string as String
    }

    // MARK: CoreMediaIO helpers

    private func cmioAddress(_ selector: CMIOObjectPropertySelector) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(
            mSelector: selector,
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
    }

    private func cameraDevices() -> [CMIOObjectID] {
        var address = cmioAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &address, 0, nil, size, &used, &ids) == noErr else { return [] }
        return ids
    }

    private func cameraIsRunning(_ camera: CMIOObjectID) -> Bool {
        var address = cmioAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
        var running: UInt32 = 0
        var used: UInt32 = 0
        return CMIOObjectGetPropertyData(camera, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &running) == noErr && running != 0
    }
}

// MARK: Palette

import SwiftUI

/// Mic = amber, camera = green: the meaning macOS, iOS and the Dynamic Island already teach.
/// The tones are picked in OKLCH so both have the same perceived lightness, with chroma kept
/// low for a black surface (the raw system orange/green are too loud on black).
struct SensorPalette: Equatable {
    /// Dots and the glance wash. OKLCH L 0.80, C 0.135.
    let accent: Color

    static let mic = SensorPalette(
        accent: Color(red: 0.967, green: 0.675, blue: 0.331) // #F7AC54, oklch(0.80 0.135 68)
    )
    static let camera = SensorPalette(
        accent: Color(red: 0.406, green: 0.846, blue: 0.612) // #68D89C, oklch(0.80 0.135 158)
    )
}

extension SensorMonitor {
    /// Camera takes precedence when both are live, as Apple's own indicator does.
    var palette: SensorPalette? {
        if cameraActive { return .camera }
        if micActive { return .mic }
        return nil
    }

    /// Header line, each part in its own color, e.g. "Mic · Zoom, Slack   Camera in use".
    var summary: Text? {
        var parts: [Text] = []
        if micActive {
            let apps = micApps.map(\.name).joined(separator: ", ")
            // Verbatim: app names come from third parties and must never be parsed as markup.
            parts.append(Text(verbatim: apps.isEmpty ? "Mic in use" : "Mic · " + apps).foregroundColor(SensorPalette.mic.accent))
        }
        if cameraActive {
            parts.append(Text(verbatim: "Camera in use").foregroundColor(SensorPalette.camera.accent))
        }
        guard var text = parts.first else { return nil }
        for part in parts.dropFirst() { text = text + Text(verbatim: "   ") + part }
        return text
    }

    /// Plain text for the launcher footer, e.g. "Mic · Zoom, Slack" or "Mic · Zoom, Camera".
    var signalText: String? {
        var parts: [String] = []
        if micActive {
            let apps = micApps.map(\.name).joined(separator: ", ")
            parts.append(apps.isEmpty ? "Mic in use" : "Mic · " + apps)
        }
        if cameraActive { parts.append("Camera") }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// Equatable key for driving animations.
    var tintKey: Int { (micActive ? 1 : 0) + (cameraActive ? 2 : 0) }
}
