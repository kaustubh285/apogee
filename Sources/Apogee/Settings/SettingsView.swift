import ApogeeCore
import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var claude: ClaudeMonitor
    @ObservedObject var hyper: HyperKeyController
    let dataFolder: URL
    let notes: NoteLibrary
    let editSnippets: () -> Void
    let editQuicklinks: () -> Void

    private static let currencies = ["USD", "EUR", "GBP", "INR", "JPY", "CAD", "AUD", "CHF", "CNY", "SGD", "HKD",
                                     "KRW", "MXN", "BRL", "AED", "NZD", "SEK", "NOK", "DKK", "ZAR"]
    private static let engines: [(name: String, url: String)] = [
        ("Google", "https://www.google.com/search?q=%s"),
        ("DuckDuckGo", "https://duckduckgo.com/?q=%s"),
        ("Bing", "https://www.bing.com/search?q=%s"),
        ("Brave", "https://search.brave.com/search?q=%s"),
        ("Kagi", "https://kagi.com/search?q=%s"),
    ]
    @State private var confirmReset = false
    private static let customTag = "custom"
    private static let zones = TimeZone.knownTimeZoneIdentifiers.sorted()

    var body: some View {
        Form {
            general
            sources
            answers
            display
            notesSection
            claudeSection
            hyperSection
            notch
            data
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 700)
        .onAppear { model.reload() }
    }

    // MARK: General

    private var general: some View {
        Section("General") {
            Toggle("Launch at login", isOn: Binding(
                get: { model.launchAtLogin != .off },
                set: { model.setLaunchAtLogin($0) }))
            if model.launchAtLogin == .needsApproval {
                Text("macOS wants your approval: System Settings, General, Login Items.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Picker("Shortcut", selection: Binding(
                get: { HotkeyChoice.from(model.value.hotkey) },
                set: { choice in model.update { $0.hotkey = choice.rawValue } })) {
                ForEach(HotkeyChoice.allCases) { Text($0.label).tag($0) }
            }
            if model.hotkeyTaken {
                Text("Another app already uses that shortcut. Pick a different one.")
                    .font(.caption).foregroundStyle(.red)
            }
            Picker("Remember the last search", selection: model.binding(\.rememberQuerySeconds)) {
                Text("Off").tag(0.0)
                Text("For 30 seconds").tag(30.0)
                Text("For 90 seconds").tag(90.0)
                Text("For 5 minutes").tag(300.0)
            }
        }
    }

    // MARK: Sources

    private var sources: some View {
        Section {
            ForEach(Feature.allCases, id: \.self) { feature in
                Toggle(isOn: model.featureBinding(feature)) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(feature.title)
                        Text(feature.detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("What the launcher searches")
        } footer: {
            Text("A switched-off source stays quiet. Your snippets, quicklinks and settings are kept.")
        }
    }

    // MARK: Answers

    private var answers: some View {
        Section("Answers") {
            Picker("Home currency", selection: model.binding(\.homeCurrency)) {
                ForEach(currencyChoices, id: \.self) { Text($0).tag($0) }
            }
            Picker("Home time zone", selection: model.binding(\.homeTimeZone)) {
                ForEach(zoneChoices, id: \.self) { Text($0.replacingOccurrences(of: "_", with: " ")).tag($0) }
            }
            Toggle(isOn: model.binding(\.downloadRates)) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Download exchange rates")
                    Text("Once a day, from ExchangeRate-API. Off: only saved rates are used.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Toggle(isOn: model.binding(\.liveRates)) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Live rates for GBP, INR, CAD and USD")
                    Text("Quotes a few minutes old from Yahoo Finance, fetched only when you convert between them. Off: the daily rates.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .disabled(!model.value.downloadRates)
            Picker("Web search", selection: Binding(
                get: { Self.engines.first { $0.url == model.value.webSearchURL }?.url ?? Self.customTag },
                set: { tag in
                    if tag == Self.customTag {
                        if Self.engines.contains(where: { $0.url == model.value.webSearchURL }) {
                            model.update { $0.webSearchURL = "https://example.com/search?q=%s" }
                        }
                    } else {
                        model.update { $0.webSearchURL = tag }
                    }
                })) {
                ForEach(Self.engines, id: \.url) { Text($0.name).tag($0.url) }
                Text("Custom").tag(Self.customTag)
            }
            if !Self.engines.contains(where: { $0.url == model.value.webSearchURL }) {
                TextField("Address with %s for the search", text: model.binding(\.webSearchURL))
                    .textFieldStyle(.roundedBorder)
            }
        }
    }

    private var currencyChoices: [String] {
        let current = model.value.homeCurrency
        return Self.currencies.contains(current) ? Self.currencies : [current] + Self.currencies
    }

    private var zoneChoices: [String] {
        let current = model.value.homeTimeZone
        return Self.zones.contains(current) ? Self.zones : [current] + Self.zones
    }

    // MARK: Display

    private var display: some View {
        Section("In the launcher") {
            Toggle("Date and battery in the search field", isOn: model.binding(\.showFieldStats))
            Toggle("CPU and memory in the footer", isOn: model.binding(\.showFooterStats))
        }
    }

    // MARK: Notes

    @State private var noteCount = 0

    private var notesSection: some View {
        Section {
            LabeledContent("Folder") {
                Text(notesFolderLabel).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
            }
            HStack {
                Button("Choose folder…", action: chooseNotesFolder)
                Button("Use Apogee's folder") { model.update { $0.notesFolder = "" } }
                    .disabled(model.value.notesFolder.isEmpty)
                Button("Open") { NSWorkspace.shared.open(notes.folder) }
            }
            Text("\(noteCount) notes indexed")
                .font(.caption).foregroundStyle(.secondary)
        } header: {
            Text("Notes")
        } footer: {
            Text("Any folder of .md and .txt files works, such as an Obsidian vault. Apogee keeps a search index of them in its data folder and only reads notes that changed.")
        }
        .onAppear { noteCount = notes.count }
        .onChange(of: model.value.notesFolder) { _, _ in
            // The index is rebuilt in the background; show the count once it has had a moment.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { noteCount = notes.count }
        }
    }

    private var notesFolderLabel: String {
        let path = model.value.notesFolder.isEmpty ? notes.folder.path : model.value.notesFolder
        return path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    private func chooseNotesFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Use as Notes Folder"
        if panel.runModal() == .OK, let url = panel.url { model.update { $0.notesFolder = url.path } }
    }

    // MARK: Claude Code

    private var claudeSection: some View {
        Section {
            LabeledContent("Hooks") {
                Text(hooksLabel).foregroundStyle(claude.hooks == .installed ? Color.secondary : Color.orange)
            }
            HStack {
                Button(claude.hooks == .notInstalled ? "Install hooks" : "Reinstall hooks") { claude.installHooks() }
                Button("Remove hooks") { claude.removeHooks() }.disabled(claude.hooks == .notInstalled)
            }
            if let error = claude.hooksError {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        } header: {
            Text("Claude Code")
        } footer: {
            Text("Adds six small hooks to ~/.claude/settings.json (your other settings are kept, and the first time a copy is saved as settings.json.apogee-backup). Each one tells Apogee a session started, needs you, or finished. Prompts are shortened to one line and stay in the data folder. Turn the source off above and nothing is recorded.")
        }
        .onAppear { claude.refreshHooks() }
    }

    private var hooksLabel: String {
        switch claude.hooks {
        case .installed: "Installed"
        case .outdated: "Installed for another copy of Apogee. Reinstall to fix."
        case .notInstalled: "Not installed"
        }
    }

    // MARK: Hyper key

    private var hyperSection: some View {
        Section {
            Toggle(isOn: model.binding(\.hyperKey)) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Caps Lock is the Hyper key")
                    Text("Hold it with another key to press ⌘⌃⌥⇧ and that key together. A quick tap on its own still does its normal job.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Toggle("Include Shift (off: Super, ⌘⌃⌥)", isOn: model.binding(\.hyperIncludesShift))
                .disabled(!model.value.hyperKey)
            Picker("Tap it on its own", selection: model.binding(\.hyperTap)) {
                ForEach(HyperTapAction.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .disabled(!model.value.hyperKey)
            if model.value.hyperKey {
                LabeledContent("Status") {
                    switch hyper.status {
                    case .active: Text("On. Caps Lock is Hyper.").foregroundStyle(.secondary)
                    case .needsPermission: Text("Needs Accessibility permission").foregroundStyle(.orange)
                    case .off: Text("Off").foregroundStyle(.secondary)
                    }
                }
                if hyper.status == .needsPermission {
                    Button("Open Accessibility settings") { HyperKeyController.openAccessibilitySettings() }
                }
            }
        } header: {
            Text("Hyper key")
        } footer: {
            Text("While this is on, Apogee reads the key code of each key you press, only to add the modifiers when Caps Lock is held. Nothing is recorded, stored or sent. Caps Lock goes back to normal when you turn this off or quit Apogee.")
        }
        .onAppear { hyper.recheck() }
    }

    // MARK: Notch

    private var notch: some View {
        Section {
            Toggle("Show the notch", isOn: model.binding(\.showNotch))
            Toggle("Glance when you hover", isOn: model.binding(\.glanceOnHover))
                .disabled(!model.value.showNotch)
            Toggle(isOn: model.binding(\.micCameraIndicators)) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Show when the mic or camera is in use")
                    Text("The notch dots, menu bar icon and launcher footer. Off: Apogee stops checking.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Notch")
        }
    }

    // MARK: Data

    private var data: some View {
        Section {
            HStack {
                Button("Open data folder") { NSWorkspace.shared.open(dataFolder) }
                Button("Edit snippets", action: editSnippets)
                Button("Edit quicklinks", action: editQuicklinks)
            }
            Button("Restore default settings…", role: .destructive) { confirmReset = true }
                .confirmationDialog("Restore all settings to their defaults?", isPresented: $confirmReset, titleVisibility: .visible) {
                    Button("Restore Defaults", role: .destructive) { model.resetToDefaults() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Your snippets, quicklinks and launch counts are kept.")
                }
        } header: {
            Text("Your data")
        } footer: {
            Text("Everything is saved as plain files in the data folder. Nothing leaves your Mac except the daily rates download, if it is on.")
        }
    }
}

/// The window that holds the settings. Created once, shown and hidden.
@MainActor
final class SettingsController {
    private var window: NSWindow?
    private let model: SettingsModel
    private let claude: ClaudeMonitor
    private let hyper: HyperKeyController
    private let dataFolder: URL
    private let notes: NoteLibrary
    private let editSnippets: () -> Void
    private let editQuicklinks: () -> Void

    init(model: SettingsModel, claude: ClaudeMonitor, hyper: HyperKeyController, dataFolder: URL, notes: NoteLibrary, editSnippets: @escaping () -> Void, editQuicklinks: @escaping () -> Void) {
        self.model = model
        self.claude = claude
        self.hyper = hyper
        self.dataFolder = dataFolder
        self.notes = notes
        self.editSnippets = editSnippets
        self.editQuicklinks = editQuicklinks
    }

    func show() {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView(model: model, claude: claude, hyper: hyper, dataFolder: dataFolder, notes: notes,
                                                                  editSnippets: editSnippets, editQuicklinks: editQuicklinks))
            let w = NSWindow(contentViewController: host)
            w.title = "Apogee Settings"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        model.reload()
        // A menu bar app has no Dock icon, so ask to come forward explicitly.
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
