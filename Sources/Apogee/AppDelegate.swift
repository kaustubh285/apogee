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
        let currency = CurrencyProvider(rates: { rateStore.table }, settings: { settings.current }, isOffline: { rateStore.lastRefreshFailed }, copy: copy)
        let time = TimeProvider(settings: { settings.current }, copy: copy)

        let snippetStore = services.snippets
        let snippets = SnippetsProvider(
            snippets: { snippetStore.all },
            copy: copy,
            paste: { [weak self] text in Paster.paste(text, into: self?.launcher?.previousApp) },
            editFile: {
                if let url = snippetStore.fileURL { NSWorkspace.shared.open(url) }
            },
            add: { trigger, text in snippetStore.set(trigger, to: text) },
            remove: { trigger in snippetStore.remove(trigger) },
            clipboard: { NSPasteboard.general.string(forType: .string) }
        )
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

        // Providers in resolution order, as in the plan: snippets, commands, math, currency, time, apps, web last.
        let launcher = LauncherController(providers: [snippets, links, audioCommands, systemCommands, math, units, dates, currency, time, apps, web], sensors: services.sensorMonitor, monitor: services.systemMonitor)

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
        launcher.onWillOpen = { [appIndex = services.appIndex, monitor = services.systemMonitor] in
            monitor.retain()   // live readouts for `sys`, only while the panel is open
            appIndex.refresh()
            settings.reload()
            snippetStore.reload()
            linkStore.reload()
            Task.detached { await rateStore.refreshIfNeeded() }
        }
        launcher.onDidClose = { [monitor = services.systemMonitor] in monitor.release() }
        self.launcher = launcher

        // Clicking the notch (or its glance) opens the launcher.
        notch.onActivate = { [weak launcher] in launcher?.open() }

        // Option + Space toggles the launcher.
        hotKey = HotKey(keyCode: HotKey.Key.space, modifiers: [.option]) { [weak launcher] in
            launcher?.toggle()
        }

        installStatusItem()

        // First run: the notch pulses once, then the card explains the three things to know.
        let welcome = WelcomeController()
        welcome.onPulse = { [weak notch] in notch?.pulse() }
        self.welcome = welcome
        welcome.showIfFirstRun()
    }

    /// A tiny menu bar item so the app can be quit without Activity Monitor.
    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = MenuBarIcon.image(mic: false, camera: false)
        let menu = NSMenu()
        menu.addItem(withTitle: "Open Launcher  (⌥Space)", action: #selector(openLauncher), keyEquivalent: "").target = self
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
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            NSLog("Apogee: launch at login failed: %@", error.localizedDescription)
        }
        refreshLaunchAtLogin()
    }

    /// Checked when enabled; "Needs approval" when macOS wants the user to allow it in System Settings.
    private func refreshLaunchAtLogin() {
        guard let item = launchAtLoginItem else { return }
        switch SMAppService.mainApp.status {
        case .enabled: item.state = .on; item.title = "Launch at Login"
        case .requiresApproval: item.state = .off; item.title = "Launch at Login (approve in System Settings)"
        default: item.state = .off; item.title = "Launch at Login"
        }
    }

    @objc private func openLauncher() { launcher?.toggle() }
    @objc private func showWelcome() { launcher?.close(); welcome?.show() }
}

extension AppDelegate: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) { refreshLaunchAtLogin() }
}
