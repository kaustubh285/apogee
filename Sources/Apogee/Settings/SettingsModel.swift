import ApogeeCore
import ServiceManagement
import SwiftUI

/// SwiftUI has its own `Settings` scene type, so the app's settings go by another name here.
typealias AppSettings = ApogeeCore.Settings

/// The shortcuts offered in Settings. ⌘Space is left out on purpose: Spotlight owns it.
enum HotkeyChoice: String, CaseIterable, Identifiable {
    case optionSpace = "option-space"
    case controlSpace = "control-space"
    case optionCommandSpace = "option-command-space"
    case controlOptionSpace = "control-option-space"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .optionSpace: "⌥ Space"
        case .controlSpace: "⌃ Space"
        case .optionCommandSpace: "⌥⌘ Space"
        case .controlOptionSpace: "⌃⌥ Space"
        }
    }

    var modifiers: NSEvent.ModifierFlags {
        switch self {
        case .optionSpace: [.option]
        case .controlSpace: [.control]
        case .optionCommandSpace: [.option, .command]
        case .controlOptionSpace: [.control, .option]
        }
    }

    static func from(_ id: String) -> HotkeyChoice { HotkeyChoice(rawValue: id) ?? .optionSpace }
}

/// The Settings window's view of `settings.json`: every change is saved at once and published,
/// and the app delegate applies it (re-registers the hotkey, shows or hides the notch, and so on).
@MainActor
final class SettingsModel: ObservableObject {
    enum LoginState { case on, off, needsApproval }

    let store: SettingsStore
    @Published private(set) var value: AppSettings
    @Published private(set) var launchAtLogin: LoginState = .off
    /// True when macOS refused the chosen shortcut (another app already has it).
    @Published var hotkeyTaken = false

    init(store: SettingsStore) {
        self.store = store
        value = store.current
        refreshLaunchAtLogin()
    }

    func update(_ change: (inout AppSettings) -> Void) { value = store.update(change) }

    /// Puts every setting back to its default. Snippets, quicklinks and launch counts are not touched.
    func resetToDefaults() { update { $0 = AppSettings() } }

    /// Picks up edits made to the file by hand.
    func reload() {
        store.reload()
        if store.current != value { value = store.current }
        refreshLaunchAtLogin()
    }

    func binding<T>(_ keyPath: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(get: { self.value[keyPath: keyPath] }, set: { new in self.update { $0[keyPath: keyPath] = new } })
    }

    func featureBinding(_ feature: Feature) -> Binding<Bool> {
        Binding(get: { self.value.isEnabled(feature) },
                set: { on in self.update { if on { $0.disabledFeatures.remove(feature) } else { $0.disabledFeatures.insert(feature) } } })
    }

    // MARK: Launch at login

    func refreshLaunchAtLogin() {
        switch SMAppService.mainApp.status {
        case .enabled: launchAtLogin = .on
        case .requiresApproval: launchAtLogin = .needsApproval
        default: launchAtLogin = .off
        }
    }

    func setLaunchAtLogin(_ on: Bool) {
        let service = SMAppService.mainApp
        do {
            if on { try service.register() } else { try service.unregister() }
        } catch {
            NSLog("Apogee: launch at login failed: %@", error.localizedDescription)
        }
        refreshLaunchAtLogin()
    }
}
