import AppKit
import ServiceManagement
import Combine
import ApogeeCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let services = Services()
    private var notch: NotchController?
    private var launcher: LauncherController?
    private var welcome: WelcomeController?
    private var hotKey: HotKey?
    private var statusItem: NSStatusItem?
    private var launchAtLoginItem: NSMenuItem?
    private var sensorObserver: AnyCancellable?
    private var commandObservers: [AnyCancellable] = []
    private var systemSnapshot: SystemSnapshot?
    private var settingsWindow: SettingsController?
    private var settingsObserver: AnyCancellable?
    private var openLauncherItem: NSMenuItem?
    private var appliedHotkey: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let notch = NotchController(services: services)
        notch.show()
        self.notch = notch
        services.audioController.start()

        services.appIndex.refreshNow()
        let apps = AppsProvider(
            apps: { [appIndex = services.appIndex] in appIndex.apps },
            counts: services.launchCounts,
            open: { app in
                let url = URL(fileURLWithPath: app.path)
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            },
            reveal: { app in
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)])
            }
        )
        let copy: @MainActor @Sendable (String) -> Void = { text in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
        let settings = services.settings
        let rateStore = services.rateStore
        let math = MathProvider(copy: copy)
        let units = UnitProvider(copy: copy)
        let dates = DateProvider(copy: copy)
        let currency = CurrencyProvider(rates: { rateStore.table }, settings: { settings.current }, isOffline: { rateStore.lastRefreshFailed },
            liveRefresh: { [weak self] in
                // Due quotes are fetched in the background, then the open answer is refreshed in place.
                Task.detached {
                    if await rateStore.refreshLiveIfNeeded() {
                        DispatchQueue.main.async { MainActor.assumeIsolated { self?.launcher?.refreshResults() } }
                    }
                }
            },
            copy: copy)
        let time = TimeProvider(settings: { settings.current }, copy: copy)

        let snippetStore = services.snippets
        let snippets = SnippetsProvider(
            snippets: { snippetStore.all },
            copy: { Paster.copyConcealed($0) },   // snippets can hold secrets: keep them out of clipboard managers
            paste: { [weak self] text in Paster.paste(text, into: self?.launcher?.previousApp) },
            editFile: {
                if let url = snippetStore.fileURL { NSWorkspace.shared.open(url) }
            },
            add: { trigger, text in snippetStore.set(trigger, to: text) },
            remove: { trigger in snippetStore.remove(trigger) },
            clipboard: { NSPasteboard.general.string(forType: .string) }
        )
        let panes = SystemPanesProvider(open: { url in NSWorkspace.shared.open(url) })
        let library = services.notes
        let notesProvider = NotesProvider(
            library: library, pins: services.notePins, copy: copy,
            paste: { [weak self] text in Paster.paste(text, into: self?.launcher?.previousApp) },
            open: { url in NSWorkspace.shared.open(url) })
        DispatchQueue.global(qos: .utility).async { library.sync() }   // so pinned notes are ready on the first open
        let linkStore = services.links
        let links = LinksProvider(
            links: { linkStore.all },
            open: { url in NSWorkspace.shared.open(url) },
            copy: copy,
            editFile: { if let url = linkStore.fileURL { NSWorkspace.shared.open(url) } },
            add: { trigger, url in linkStore.set(trigger, to: url) },
            remove: { trigger in linkStore.remove(trigger) }
        )
        let web = WebFallbackProvider(settings: { settings.current }, open: { url in NSWorkspace.shared.open(url) })

        let snapshot = SystemSnapshot(monitor: services.systemMonitor)
        systemSnapshot = snapshot
        let audioCommands = CommandAdapters.audioProvider(services.audioController)
        let systemCommands = snapshot.provider()

        // Providers in resolution order: settings command, snippets, quicklinks, commands, math, units, dates,
        // currency, time, apps, System Settings panes, web last. Each can be switched off in Settings.
        let prefs = services.prefs
        let current: @Sendable () -> Settings = { settings.current }
        func gate(_ feature: Feature, _ provider: any SearchProvider) -> any SearchProvider {
            GatedProvider(feature, settings: current, provider)
        }
        let settingsCommand = SettingsCommandProvider(open: { [weak self] in self?.settingsWindow?.show() })
        let claudeMonitor = services.claude
        let claudeSessions = ClaudeProvider(
            sessions: { MainActor.assumeIsolated { claudeMonitor.sessions } },
            jump: { claudeMonitor.jump($0) },
            dismiss: { claudeMonitor.dismiss($0) },
            openSettings: { [weak self] in self?.settingsWindow?.show() },
            hooksInstalled: { MainActor.assumeIsolated { claudeMonitor.hooks != .notInstalled } })
        let launcher = LauncherController(
            providers: [settingsCommand, gate(.claude, claudeSessions), gate(.notes, PinnedNotesProvider(notesProvider)), gate(.snippets, snippets), gate(.quicklinks, links), gate(.audio, audioCommands),
                        gate(.system, systemCommands), gate(.math, math), gate(.units, units), gate(.dates, dates),
                        gate(.currency, currency), gate(.time, time), gate(.apps, apps), gate(.systemPanes, panes), gate(.notes, notesProvider), gate(.web, web)],
            sensors: services.sensorMonitor, claude: services.claude, monitor: services.systemMonitor, prefs: prefs)

        // Live data under an open panel: headphones connecting, volume changing, processes loading.
        let audio = services.audioController
        snapshot.onChange = { [weak launcher] in launcher?.refreshResults() }
        commandObservers = [
            audio.$headphones.dropFirst().receive(on: DispatchQueue.main).sink { [weak launcher] _ in launcher?.refreshResults() },
            audio.$busyHeadphones.dropFirst().receive(on: DispatchQueue.main).sink { [weak launcher] _ in launcher?.refreshResults() },
            audio.$volume.dropFirst().receive(on: DispatchQueue.main).sink { [weak launcher] _ in launcher?.refreshResults() },
            audio.$isMuted.dropFirst().receive(on: DispatchQueue.main).sink { [weak launcher] _ in launcher?.refreshResults() },
            // The `sys` readouts update as new samples arrive while the panel is open.
            services.systemMonitor.$network.dropFirst().receive(on: DispatchQueue.main).sink { [weak launcher] _ in launcher?.refreshResults() },
        ]
        // On each open: rebuild the app list, pick up settings edits, and refresh rates if they are over a day old.
        launcher.rememberFor = { settings.current.rememberQuerySeconds }
        launcher.onWillOpen = { [weak launcher, appIndex = services.appIndex, monitor = services.systemMonitor] in
            monitor.retain()   // live readouts for `sys`, only while the panel is open
            claudeMonitor.reload()
            claudeMonitor.markSeen()
            appIndex.refresh()
            settings.reload()
            snippetStore.reload()
            linkStore.reload()
            // Bring the notes index up to date in the background; only changed notes are read again.
            DispatchQueue.global(qos: .utility).async {
                if library.sync() { DispatchQueue.main.async { MainActor.assumeIsolated { launcher?.refreshResults() } } }
            }
            if settings.current.downloadRates { Task.detached { await rateStore.refreshIfNeeded() } }
        }
        launcher.onDidClose = { [monitor = services.systemMonitor] in monitor.release() }
        self.launcher = launcher

        // Clicking the notch (or its glance) opens the launcher.
        notch.onActivate = { [weak launcher] in launcher?.open() }

        installStatusItem()
        settingsWindow = SettingsController(
            model: prefs, claude: claudeMonitor, hyper: services.hyper, dataFolder: Services.supportFolder, notes: library,
            editSnippets: { if let url = snippetStore.fileURL { NSWorkspace.shared.open(url) } },
            editQuicklinks: { if let url = linkStore.fileURL { NSWorkspace.shared.open(url) } })

        // Settings changes apply at once: the shortcut, the notch, the sensors, and the menu text.
        applySettings(prefs.value)
        settingsObserver = prefs.$value.dropFirst().sink { [weak self] value in self?.applySettings(value) }

        // First run: the notch pulses once, then the card explains the three things to know.
        let welcome = WelcomeController(hotkeyLabel: { HotkeyChoice.from(settings.current.hotkey).label })
        welcome.onPulse = { [weak notch] in notch?.pulse() }
        self.welcome = welcome
        welcome.showIfFirstRun()
        if CommandLine.arguments.contains("--settings") { settingsWindow?.show() }   // handy for development
    }

    /// A tiny menu bar item so the app can be quit without Activity Monitor.
    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = MenuBarIcon.image(mic: false, camera: false)
        let menu = NSMenu()
        let open = menu.addItem(withTitle: "Open Launcher", action: #selector(openLauncher), keyEquivalent: "")
        open.target = self
        openLauncherItem = open
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Show Welcome", action: #selector(showWelcome), keyEquivalent: "").target = self
        menu.addItem(.separator())
        let login = menu.addItem(withTitle: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        login.target = self
        launchAtLoginItem = login
        menu.delegate = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Apogee", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item

        // Idle, mic live, camera live: the icon mirrors the notch's dots.
        let sensors = services.sensorMonitor
        sensorObserver = sensors.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.statusItem?.button?.image = MenuBarIcon.image(mic: sensors.micActive, camera: sensors.cameraActive)
                }
            }
        }
    }

    @objc private func toggleLaunchAtLogin() {
        let model = services.prefs
        model.refreshLaunchAtLogin()
        model.setLaunchAtLogin(model.launchAtLogin == .off)
        refreshLaunchAtLogin()
    }

    /// Checked when enabled; "Needs approval" when macOS wants the user to allow it in System Settings.
    private func refreshLaunchAtLogin() {
        guard let item = launchAtLoginItem else { return }
        services.prefs.refreshLaunchAtLogin()
        switch services.prefs.launchAtLogin {
        case .on: item.state = .on; item.title = "Launch at Login"
        case .needsApproval: item.state = .off; item.title = "Launch at Login (approve in System Settings)"
        case .off: item.state = .off; item.title = "Launch at Login"
        }
    }

    @objc private func openSettings() { launcher?.close(); settingsWindow?.show() }

    /// Puts the current settings into effect. Cheap, so it runs on every change.
    private func applySettings(_ value: Settings) {
        let choice = HotkeyChoice.from(value.hotkey)
        if appliedHotkey != value.hotkey {
            appliedHotkey = value.hotkey
            hotKey = nil   // release the old shortcut first so a new one that overlaps it can register
            hotKey = HotKey(keyCode: HotKey.Key.space, modifiers: choice.modifiers) { [weak self] in self?.launcher?.toggle() }
            services.prefs.hotkeyTaken = !(hotKey?.isRegistered ?? false)
        }
        openLauncherItem?.title = "Open Launcher  (\(choice.label.replacingOccurrences(of: " ", with: "")))"
        notch?.setVisible(value.showNotch)
        notch?.setGlanceEnabled(value.glanceOnHover)
        services.sensorMonitor.setEnabled(value.micCameraIndicators)
        services.claude.setEnabled(value.isEnabled(.claude))
        services.hyper.apply(enabled: value.hyperKey, includesShift: value.hyperIncludesShift, tapAction: value.hyperTap)
        let notes = services.notes
        let wanted = Services.notesFolder(from: value)
        if notes.folder.standardizedFileURL != (wanted ?? notes.folder).standardizedFileURL || (wanted == nil && !notes.isUsingDefaultFolder) {
            notes.setFolder(wanted)
            DispatchQueue.global(qos: .utility).async { notes.sync() }
        }
    }

    /// Gives Caps Lock back: the remap lasts until restart, so it must not outlive the app.
    func applicationWillTerminate(_ notification: Notification) { services.hyper.teardown() }

    @objc private func openLauncher() { launcher?.toggle() }
    @objc private func showWelcome() { launcher?.close(); welcome?.show() }
}

extension AppDelegate: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) { refreshLaunchAtLogin() }
}
