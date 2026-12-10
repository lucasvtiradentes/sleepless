import AppKit
import Combine
import SwiftUI

private final class SettingsPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        level = .floating
        collectionBehavior = [.fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        guard event.type == .leftMouseDown else {
            super.sendEvent(event)
            return
        }

        let startOrigin = frame.origin
        let startMouse = NSEvent.mouseLocation
        var dragged = false

        while let next = NSApp.nextEvent(
            matching: [.leftMouseDragged, .leftMouseUp],
            until: .distantFuture,
            inMode: .eventTracking,
            dequeue: true
        ) {
            switch next.type {
            case .leftMouseDragged:
                let current = NSEvent.mouseLocation
                let dx = current.x - startMouse.x
                let dy = current.y - startMouse.y
                if !dragged, hypot(dx, dy) >= 4 {
                    dragged = true
                }
                if dragged {
                    setFrameOrigin(NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy))
                }
            case .leftMouseUp:
                if !dragged {
                    super.sendEvent(event)
                    super.sendEvent(next)
                }
                return
            default:
                break
            }
        }
    }
}

struct SettingsView: View {
    let updater: Updater
    let setKeepAwake: (Bool) -> Void
    let onSleepControlChanged: () -> Void
    let onClose: () -> Void
    @AppStorage(AppSettings.displayOffKey) private var displayOff = true
    @AppStorage(AppSettings.setVolumeKey) private var setVolume = true
    @AppStorage(AppSettings.volumeKey) private var volume = 0
    @AppStorage(AppSettings.lockKey) private var lock = true
    @AppStorage(AppSettings.minimumBatteryKey) private var minimumBattery = 15
    // The user's choice, like the menu, so a paused session can still be switched off.
    @State private var keepAwake = AppSettings.wantsAwake
    @State private var openAtLogin = LoginItem.isEnabled
    @State private var sleepAuthorized = SleepControl.isAuthorized

    // The menu, the safety timer and the first Keep Awake change state while the panel is open or
    // hidden, and macOS sends no event for any of them.
    private let poll = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Sleepless")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .background(.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Close")
            }

            Divider()

            sectionTitle("General")
            toggleRow(
                "Keep awake",
                isOn: Binding(
                    get: { keepAwake },
                    set: { awake in
                        setKeepAwake(awake)
                        refresh()
                    }))
            toggleRow("Open at login", isOn: $openAtLogin)
                .onChange(of: openAtLogin) { _, enabled in
                    // A failed change flips the switch back to launchd's real state; that flip
                    // re-enters here and stops at the guard, since it already matches launchd.
                    guard enabled != LoginItem.isEnabled else { return }
                    if !LoginItem.setEnabled(enabled) { openAtLogin = LoginItem.isEnabled }
                }
            sliderRow(
                "Pause on low battery", percent: $minimumBattery,
                valueText: minimumBattery == 0 ? "Off" : "\(minimumBattery)%",
                icons: ("battery.0percent", "battery.100percent"))

            sectionTitle("When the lid closes")
                .padding(.top, 4)
            toggleRow("Turn off the display", isOn: $displayOff)
            toggleRow("Lock the Mac", isOn: $lock)
            sliderRow(
                "Set volume", isOn: $setVolume, percent: $volume,
                valueText: !setVolume ? "Unchanged" : volume == 0 ? "Muted" : "\(volume)%",
                icons: ("speaker.slash.fill", "speaker.wave.3.fill"))

            sectionTitle("Permissions")
                .padding(.top, 4)
            // The switch shows whether the sudoers rule exists and moves only when the rule changes.
            toggleRow("Sleep control", isOn: Binding(get: { sleepAuthorized }, set: setSleepControl))

            sectionTitle("Updates")
                .padding(.top, 4)
            HStack(spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Version")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                    Text(Updater.displayVersion)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Button("Check for Updates") {
                    updater.checkForUpdates()
                }
                .controlSize(.small)
                .disabled(Updater.isLocalBuild)
                .help(Updater.isLocalBuild ? "Built from source: pull and run make install to update" : "")
            }
            .rowCard(height: 36)
        }
        .padding(16)
        .frame(width: 360)
        .tint(.blue)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(.white.opacity(0.18), lineWidth: 1)
        )
        .onAppear {
            openAtLogin = LoginItem.isEnabled
            refresh()
        }
        .onReceive(poll) { _ in refresh() }
    }

    private func refresh() {
        keepAwake = AppSettings.wantsAwake
        sleepAuthorized = SleepControl.isAuthorized
    }

    /// A 0-100% slider with an optional switch. The slider stays visible and only dims when the
    /// switch is off, so the panel never changes height.
    private func sliderRow(
        _ title: String, isOn: Binding<Bool>? = nil, percent: Binding<Int>, valueText: String,
        icons: (low: String, high: String)
    ) -> some View {
        let range = AppSettings.percentRange
        let enabled = isOn?.wrappedValue ?? true
        return VStack(spacing: 6) {
            HStack(spacing: 10) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                Spacer(minLength: 4)
                Text(valueText)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                if let isOn {
                    Toggle(title, isOn: isOn)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }
            // The switch's height, so rows with and without one match.
            .frame(minHeight: 20)
            HStack(spacing: 8) {
                Image(systemName: icons.low)
                // No step: on macOS a stepped Slider draws a tick mark per step.
                Slider(
                    value: Binding(
                        get: { Double(percent.wrappedValue) },
                        set: { percent.wrappedValue = Int(($0 / 5).rounded()) * 5 }),
                    in: Double(range.lowerBound)...Double(range.upperBound)
                )
                .controlSize(.small)
                Image(systemName: icons.high)
            }
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.4)
        }
        .padding(.vertical, 9)
        .rowCard(height: nil)
    }

    /// Flipping the switch asks for the admin password.
    private func setSleepControl(_ enabled: Bool) {
        do {
            if enabled { try SleepControl.authorize() } else { try SleepControl.revoke() }
        } catch {
            Log.write("sleep control change failed: \(error.localizedDescription)")
        }
        onSleepControlChanged()
        refresh()
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(.secondary)
            .padding(.leading, 2)
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
            Spacer(minLength: 4)
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .rowCard(height: 36)
    }
}

extension View {
    /// The rounded card every Settings row sits on.
    fileprivate func rowCard(height: CGFloat?) -> some View {
        padding(.horizontal, 10)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

@MainActor
final class SettingsWindow {
    private let updater: Updater
    private let setKeepAwake: (Bool) -> Void
    private let onSleepControlChanged: () -> Void
    private var panel: NSPanel?

    init(
        updater: Updater, setKeepAwake: @escaping (Bool) -> Void, onSleepControlChanged: @escaping () -> Void
    ) {
        self.updater = updater
        self.setKeepAwake = setKeepAwake
        self.onSleepControlChanged = onSleepControlChanged
    }

    func show() {
        if panel == nil {
            let panel = SettingsPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 470))
            let view = SettingsView(
                updater: updater, setKeepAwake: setKeepAwake,
                onSleepControlChanged: onSleepControlChanged
            ) { [weak panel] in
                panel?.close()
            }
            let hosting = NSHostingView(rootView: view)
            hosting.layoutSubtreeIfNeeded()
            panel.setContentSize(hosting.fittingSize)
            panel.contentView = hosting
            panel.center()
            self.panel = panel
        }
        // A menu bar app is never frontmost, and macOS 14+ refuses a polite activate(), which leaves
        // the window behind others and inactive, drawing every switch gray instead of blue.
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
        panel?.orderFrontRegardless()
    }
}
