import Foundation

/// User preferences shared by the menu, the lid actions and the Settings window through UserDefaults.
enum AppSettings {
    static let wantsAwakeKey = "wantsAwake"
    static let displayOffKey = "lidClosedDisplayOff"
    static let setVolumeKey = "lidClosedSetVolume"
    static let volumeKey = "lidClosedVolume"
    static let lockKey = "lidClosedLock"
    static let minimumBatteryKey = "minimumBatteryPercent"

    static let percentRange = 0...100

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            displayOffKey: true,
            setVolumeKey: true,
            volumeKey: 0,
            lockKey: true,
            minimumBatteryKey: 15,
        ])
    }

    /// The user's choice, kept across launches so a restart, which resets SleepDisabled, re-arms it.
    static var wantsAwake: Bool {
        get { UserDefaults.standard.bool(forKey: wantsAwakeKey) }
        set { UserDefaults.standard.set(newValue, forKey: wantsAwakeKey) }
    }

    static var displayOff: Bool { UserDefaults.standard.bool(forKey: displayOffKey) }
    static var setVolume: Bool { UserDefaults.standard.bool(forKey: setVolumeKey) }
    static var lock: Bool { UserDefaults.standard.bool(forKey: lockKey) }

    /// Output volume, in percent, while the lid is closed; 0 mutes.
    static var volume: Int {
        percent(forKey: volumeKey)
    }

    /// Battery level, in percent, below which Keep Awake pauses while unplugged; 0 never pauses.
    static var minimumBattery: Int {
        percent(forKey: minimumBatteryKey)
    }

    private static func percent(forKey key: String) -> Int {
        min(max(UserDefaults.standard.integer(forKey: key), percentRange.lowerBound), percentRange.upperBound)
    }
}
