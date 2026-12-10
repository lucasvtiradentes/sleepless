import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let checkInterval: TimeInterval = 30
    /// Written by scripts/install.sh before it restarts the app, so the old process keeps the Mac
    /// awake through the swap instead of letting a closed-lid Mac fall asleep mid-install.
    static let handoffMarker = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/sleepless/handoff")
    private static let handoffMaxAge: TimeInterval = 120

    private var statusItem: NSStatusItem?
    private var timer: Timer?
    private var terminationSource: DispatchSourceSignal?
    private var lastMessage: String?
    private var lidMonitor: LidMonitor?
    private let lidActions = LidActions()
    private let updater = Updater()
    private lazy var settingsWindow = SettingsWindow(
        updater: updater,
        setKeepAwake: { [weak self] awake in self?.setAwake(awake) },
        onSleepControlChanged: { [weak self] in self?.sleepControlChanged() }
    )

    private var wantsAwake: Bool {
        get { AppSettings.wantsAwake }
        set { AppSettings.wantsAwake = newValue }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppSettings.registerDefaults()
        try? FileManager.default.removeItem(at: Self.handoffMarker)
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        // No left state column, so every label starts at the same edge.
        menu.showsStateColumn = false
        item.menu = menu
        statusItem = item

        handleTerminationSignal()
        NotificationCenter.default.addObserver(
            self, selector: #selector(thermalStateChanged),
            name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        let timer = Timer(timeInterval: Self.checkInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.enforce() }
        }
        // Common modes keep the heat check running while a modal alert is open.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        // Only transitions act, so a restart with the lid already closed does not lock or change the volume.
        lidMonitor = LidMonitor { [weak self] closed in self?.lidChanged(closed) }

        if wantsAwake { apply(true) }
        refreshIcon()
        Log.write("started \(Updater.version), keep awake \(SleepControl.isSleepDisabled() ? "on" : "off")")
    }

    func applicationWillTerminate(_ notification: Notification) {
        if isHandoff() {
            Log.write("restarting for an update, keeping the Mac awake")
            return
        }
        // Never leave the Mac unable to sleep once nothing is watching the heat.
        if SleepControl.isSleepDisabled() { try? SleepControl.setSleepDisabled(false) }
        Log.write("quit, lid sleep restored")
    }

    private func isHandoff() -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: Self.handoffMarker.path)
        guard let created = attributes?[.modificationDate] as? Date else { return false }
        return Date().timeIntervalSince(created) < Self.handoffMaxAge
    }

    /// Lid actions only matter while the Mac is kept awake; otherwise closing the lid sleeps it anyway.
    private func lidChanged(_ closed: Bool) {
        if closed {
            guard SleepControl.isSleepDisabled() else { return }
            lidActions.lidClosed()
        } else {
            lidActions.lidOpened()
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let tabStop = rightTabStop(for: ["Keep Awake", "Open", "Quit"])
        // Kept short on purpose: the icon and the trailing checkmark already show the state.
        let toggle = NSMenuItem(title: "", action: #selector(toggleAwake), keyEquivalent: "")
        toggle.target = self
        // The user's choice, so a session that a low battery paused still shows as on, next to why.
        toggle.attributedTitle = toggleTitle(awake: wantsAwake, tabStop: tabStop)
        menu.addItem(toggle)
        if let lastMessage {
            let message = NSMenuItem(title: lastMessage, action: nil, keyEquivalent: "")
            message.isEnabled = false
            menu.addItem(message)
        }
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Open", action: #selector(showOptionsWindow), keyEquivalent: "")
        settings.target = self
        menu.addItem(settings)
        // A custom selector instead of terminate(_:), which macOS 26 decorates with an icon.
        let quit = NSMenuItem(title: "Quit", action: #selector(quitApp), keyEquivalent: "")
        quit.target = self
        menu.addItem(quit)
    }

    /// "Keep Awake" with the checkmark pushed to the right edge by a right-aligned tab stop.
    private func toggleTitle(awake: Bool, tabStop: CGFloat) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.tabStops = [NSTextTab(textAlignment: .right, location: tabStop)]
        return NSAttributedString(
            string: awake ? "Keep Awake\t\u{2713}" : "Keep Awake",
            attributes: [.paragraphStyle: paragraph, .font: NSFont.menuFont(ofSize: 0)])
    }

    private func rightTabStop(for titles: [String]) -> CGFloat {
        let font = NSFont.menuFont(ofSize: 0)
        let widest = titles.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 100
        return ceil(widest) + 28
    }

    /// Revoking the permission also turns lid sleep back on, so the saved choice must follow.
    private func sleepControlChanged() {
        if !SleepControl.isAuthorized { wantsAwake = false }
        refreshIcon()
    }

    @objc private func showOptionsWindow() {
        settingsWindow.show()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    @objc private func toggleAwake() {
        setAwake(!wantsAwake)
    }

    /// The one path for the menu and the Settings panel, so both run the same safety check.
    private func setAwake(_ awake: Bool) {
        wantsAwake = awake
        apply(awake)
    }

    // ProcessInfo posts this on an arbitrary thread, so hop to the main actor.
    @objc nonisolated private func thermalStateChanged() {
        Task { @MainActor in self.enforce() }
    }

    private func apply(_ awake: Bool) {
        if awake, let reason = SafetyGuard.stopReason() {
            if reason.resumes {
                // A low battery keeps the choice, so enforce() turns it on once the battery recovers.
                // That timer never prompts, so install the rule now, while the user is here.
                do {
                    try SleepControl.authorize()
                    lastMessage = "Paused: \(reason)"
                } catch {
                    wantsAwake = false
                    lastMessage = error.localizedDescription
                }
            } else {
                wantsAwake = false
                lastMessage = "Not turned on: \(reason)"
            }
            refreshIcon()
            return
        }
        do {
            try SleepControl.setSleepDisabled(awake)
            lastMessage = nil
        } catch {
            wantsAwake = false
            lastMessage = error.localizedDescription
        }
        refreshIcon()
    }

    /// Runs on a timer and on heat changes: ends the session when it is no longer safe, and brings
    /// back one that a low battery paused once it is safe again.
    private func enforce() {
        let reason = SafetyGuard.stopReason()
        // Heat ends the session even while a low battery has it paused.
        if let reason, !reason.resumes { wantsAwake = false }
        if SleepControl.isSleepDisabled(), let reason {
            do {
                try SleepControl.setSleepDisabled(false)
                lastMessage = "\(reason.resumes ? "Paused" : "Turned off"): \(reason)"
                Log.write("\(reason.resumes ? "paused" : "turned off"): \(reason)")
            } catch {
                lastMessage = "Could not turn off (\(reason)): \(error.localizedDescription)"
            }
        } else if reason == nil, wantsAwake, !SleepControl.isSleepDisabled(), SleepControl.isAuthorized {
            // isAuthorized keeps this timer path from ever raising the password prompt.
            apply(true)
            if SleepControl.isSleepDisabled() { Log.write("resumed") }
        }
        refreshIcon()
    }

    private func refreshIcon() {
        let awake = SleepControl.isSleepDisabled()
        let image = NSImage(
            systemSymbolName: awake ? "cup.and.saucer.fill" : "moon.zzz",
            accessibilityDescription: awake ? "Keeping the Mac awake" : "Mac sleeps normally")
        image?.isTemplate = true
        statusItem?.button?.image = image
    }

    /// launchd stops agents with SIGTERM, which skips applicationWillTerminate unless routed here.
    private func handleTerminationSignal() {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { NSApp.terminate(nil) }
        source.resume()
        terminationSource = source
    }
}
