import AppKit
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
    let onClose: () -> Void
    @AppStorage(AppSettings.displayOffKey) private var displayOff = true
    @AppStorage(AppSettings.muteKey) private var mute = true
    @AppStorage(AppSettings.lockKey) private var lock = true
    @AppStorage(AppSettings.minimumBatteryKey) private var minimumBattery = AppSettings.defaultMinimumBattery
    @AppStorage(UpdateChannel.defaultsKey) private var updateChannel = UpdateChannel.stable.rawValue
    @State private var openAtLogin = LoginItem.isEnabled

    private var sleepAuthorized: Bool {
        FileManager.default.fileExists(atPath: SleepControl.sudoersPath)
    }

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
            toggleRow("Open at login", isOn: $openAtLogin)
                .onChange(of: openAtLogin) { _, enabled in
                    // A failed change flips the switch back to launchd's real state; that flip
                    // re-enters here and stops at the guard, since it already matches launchd.
                    guard enabled != LoginItem.isEnabled else { return }
                    if !LoginItem.setEnabled(enabled) { openAtLogin = LoginItem.isEnabled }
                }

            sectionTitle("When the lid closes")
                .padding(.top, 4)
            toggleRow("Turn off the display", isOn: $displayOff)
            toggleRow("Mute sound", isOn: $mute)
            toggleRow("Lock the Mac", isOn: $lock)

            sectionTitle("Battery")
                .padding(.top, 4)
            HStack(spacing: 8) {
                Text("Turn off below")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                Spacer(minLength: 4)
                Text("\(minimumBattery)%")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Stepper("", value: $minimumBattery, in: AppSettings.batteryRange, step: 5)
                    .labelsHidden()
            }
            .padding(.horizontal, 10)
            .frame(height: 38)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            sectionTitle("Permissions")
                .padding(.top, 4)
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sleep control")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                    Text("Allows pmset to keep the Mac awake with the lid closed")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Text(sleepAuthorized ? "Authorized" : "On first use")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(sleepAuthorized ? .green : .orange)
            }
            .padding(.horizontal, 10)
            .frame(height: 44)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            sectionTitle("Updates")
                .padding(.top, 4)
            HStack(spacing: 8) {
                Text("Channel")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                Spacer(minLength: 4)
                Picker("Channel", selection: $updateChannel) {
                    ForEach(UpdateChannel.allCases) { channel in
                        Text(channel.title).tag(channel.rawValue)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 130)
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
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
            }
            .padding(.horizontal, 10)
            .frame(height: 44)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .padding(16)
        .frame(width: 360)
        .tint(.blue)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(.white.opacity(0.18), lineWidth: 1)
        )
        .onAppear { openAtLogin = LoginItem.isEnabled }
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
        .padding(.horizontal, 10)
        .frame(height: 36)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

@MainActor
final class SettingsWindow {
    private let updater: Updater
    private var panel: NSPanel?

    init(updater: Updater) {
        self.updater = updater
    }

    func show() {
        if panel == nil {
            let panel = SettingsPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 470))
            let view = SettingsView(updater: updater) { [weak panel] in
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
