import Foundation

/// Conditions that must end a lid-closed session, because a closed Mac in a bag cannot cool down.
enum SafetyGuard {
    /// Returns why the Mac must be allowed to sleep, or nil when keeping it awake is safe.
    static func stopReason() -> String? {
        if ProcessInfo.processInfo.thermalState == .critical {
            return "Mac is too hot"
        }
        return nil
    }
}
