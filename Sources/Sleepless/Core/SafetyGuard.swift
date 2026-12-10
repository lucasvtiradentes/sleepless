import Foundation
import IOKit.ps

/// Conditions that must end a lid-closed session, because a closed Mac in a bag cannot cool down
/// and would otherwise drain the battery to zero.
enum SafetyGuard {
    enum StopReason: CustomStringConvertible {
        case tooHot
        case lowBattery(percent: Int)

        var description: String {
            switch self {
            case .tooHot: "Mac is too hot"
            case .lowBattery(let percent): "battery at \(percent)%"
            }
        }

        /// Low battery passes once the Mac charges or is plugged in, so the session comes back by
        /// itself; heat ends it for good, since a Mac that overheated in a bag would heat up again.
        var resumes: Bool {
            if case .lowBattery = self { return true }
            return false
        }
    }

    struct Battery {
        let percent: Int
        let onBattery: Bool
    }

    /// Nil on a Mac without a battery.
    static func battery() -> Battery? {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        for source in sources {
            guard
                let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue()
                    as? [String: Any],
                let current = description[kIOPSCurrentCapacityKey] as? Int,
                let max = description[kIOPSMaxCapacityKey] as? Int, max > 0
            else { continue }
            let state = description[kIOPSPowerSourceStateKey] as? String
            return Battery(percent: current * 100 / max, onBattery: state == kIOPSBatteryPowerValue)
        }
        return nil
    }

    /// Returns why the Mac must be allowed to sleep, or nil when keeping it awake is safe.
    static func stopReason() -> StopReason? {
        if ProcessInfo.processInfo.thermalState == .critical {
            return .tooHot
        }
        if let battery = battery(), battery.onBattery,
            battery.percent < AppSettings.minimumBattery
        {
            return .lowBattery(percent: battery.percent)
        }
        return nil
    }
}
