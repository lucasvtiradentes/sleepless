import Foundation

/// What happens when the lid closes while the Mac is kept awake, and how it is undone when it opens.
@MainActor
final class LidActions {
    private static let savedVolumeKey = "volumeBeforeLidClose"
    private static let savedMutedKey = "mutedBeforeLidClose"

    /// The volume before the lid closed, persisted so a restart with the lid closed still restores
    /// it on the next open. Nil when this app did not change the volume.
    private var savedVolume: (level: Int, muted: Bool)? {
        get {
            guard let level = UserDefaults.standard.object(forKey: Self.savedVolumeKey) as? Int else { return nil }
            return (level, UserDefaults.standard.bool(forKey: Self.savedMutedKey))
        }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue.level, forKey: Self.savedVolumeKey)
                UserDefaults.standard.set(newValue.muted, forKey: Self.savedMutedKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.savedVolumeKey)
                UserDefaults.standard.removeObject(forKey: Self.savedMutedKey)
            }
        }
    }

    func lidClosed() {
        var done: [String] = []
        if AppSettings.setVolume, let current = volumeSettings() {
            // Keeps the first saved volume when the lid closes twice without an open in between.
            if savedVolume == nil { savedVolume = current }
            let target = AppSettings.volume
            // Muting keeps the level, so a later manual unmute is not silent.
            _ = appleScript(
                target == 0
                    ? "set volume with output muted"
                    : "set volume output volume \(target) without output muted")
            done.append(target == 0 ? "muted" : "volume \(target)%")
        }
        if AppSettings.lock {
            lockScreen()
            done.append("locked")
        }
        // Locking only asks loginwindow, which then draws the lock screen and can wake the display,
        // so turn it off a moment later.
        if AppSettings.displayOff {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                self?.run("/usr/bin/pmset", ["displaysleepnow"])
            }
            done.append("display off")
        }
        Log.write("lid closed: \(done.isEmpty ? "no actions" : done.joined(separator: ", "))")
    }

    /// Only undoes what this app did, so a volume the user set by hand stays as it was.
    func lidOpened() {
        if let saved = savedVolume {
            _ = appleScript("set volume output volume \(saved.level) \(saved.muted ? "with" : "without") output muted")
            savedVolume = nil
        }
        Log.write("lid opened")
    }

    /// Nil when the output device has no volume control, such as some HDMI or USB outputs.
    private func volumeSettings() -> (level: Int, muted: Bool)? {
        let script = """
            set s to get volume settings
            return ((output volume of s) as text) & "," & ((output muted of s) as text)
            """
        let parts = appleScript(script)?.stringValue?.split(separator: ",") ?? []
        guard parts.count == 2, let level = Int(parts[0]) else { return nil }
        return (level, parts[1] == "true")
    }

    /// The same call the Lock Screen menu item uses; it lives in a private framework with no public API.
    private func lockScreen() {
        guard
            let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_NOW),
            let symbol = dlsym(handle, "SACLockScreenImmediate")
        else {
            Log.write("lock failed: SACLockScreenImmediate not found")
            return
        }
        typealias LockFunction = @convention(c) () -> Int32
        _ = unsafeBitCast(symbol, to: LockFunction.self)()
    }

    private func appleScript(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error { Log.write("AppleScript failed: \(error)") }
        return result
    }

    private func run(_ path: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        try? process.run()
        process.waitUntilExit()
    }
}
