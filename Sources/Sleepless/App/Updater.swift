import AppKit

enum UpdateChannel: String, CaseIterable, Identifiable {
    case stable
    case beta

    static let defaultsKey = "updateChannel"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .stable: "Stable"
        case .beta: "Beta"
        }
    }

    static var current: UpdateChannel {
        get { UpdateChannel(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? .stable }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey) }
    }
}

struct SemVer: Comparable, Equatable {
    let major: Int
    let minor: Int
    let patch: Int
    let beta: Int?

    static func < (lhs: SemVer, rhs: SemVer) -> Bool {
        if (lhs.major, lhs.minor, lhs.patch) != (rhs.major, rhs.minor, rhs.patch) {
            return (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
        }
        switch (lhs.beta, rhs.beta) {
        case (nil, nil), (nil, .some): return false
        case (.some, nil): return true
        case (let a?, let b?): return a < b
        }
    }
}

enum UpdateError: LocalizedError {
    case noRelease
    case badResponse(Int)

    var errorDescription: String? {
        switch self {
        case .noRelease: "No release is published on GitHub yet."
        case .badResponse(let status): "GitHub answered with status \(status)."
        }
    }
}

/// Checks GitHub for a newer release and installs it with the same script as the first install.
/// A build from source has version "dev" and updates with `make install` instead.
@MainActor
final class Updater {
    static let repository = "lucasvtiradentes/sleepless"

    /// A release tag such as v0.1.0, or "dev". scripts/install.sh writes it without the "v" to the
    /// bundle's Info.plist; `make dev` runs outside a bundle, so it has none.
    static let version: String = {
        guard let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            short != "dev"
        else { return "dev" }
        return "v\(short)"
    }()

    static var isLocalBuild: Bool { parse(version) == nil }

    static var displayVersion: String { isLocalBuild ? "Local build" : version }

    private var checking = false
    /// Set once an installer starts, so a second click cannot start another one.
    private var updating = false

    func checkForUpdates() {
        guard !Self.isLocalBuild else {
            alert(
                "Local build",
                "This copy was built from source. To update, pull the repository and run make install.")
            return
        }
        guard !checking, !updating else { return }
        checking = true
        Task {
            defer { checking = false }
            do {
                let latest = try await Self.latestTag(channel: UpdateChannel.current)
                // Only a well-formed tag reaches the installer's shell command below.
                guard let latestVersion = Self.parse(latest), let current = Self.parse(Self.version),
                    current < latestVersion
                else {
                    alert("You're up to date", "Sleepless \(Self.version) is the latest version.")
                    return
                }
                if confirm(
                    "Sleepless \(latest) is available",
                    "You have \(Self.version). Sleepless restarts after the update and keeps the Mac awake meanwhile.",
                    button: "Update")
                {
                    install(latest)
                }
            } catch {
                alert("Could not check for updates", error.localizedDescription)
            }
        }
    }

    private static func latestTag(channel: UpdateChannel) async throws -> String {
        let endpoint =
            channel == .beta
            ? "https://api.github.com/repos/\(repository)/releases?per_page=20"
            : "https://api.github.com/repos/\(repository)/releases/latest"
        var request = URLRequest(url: URL(string: endpoint)!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status != 404 else { throw UpdateError.noRelease }
        guard status == 200 else { throw UpdateError.badResponse(status) }
        if channel == .beta {
            guard let list = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
                throw UpdateError.badResponse(status)
            }
            for item in list where (item["draft"] as? Bool) != true {
                if let tag = item["tag_name"] as? String, parse(tag) != nil { return tag }
            }
            throw UpdateError.noRelease
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let tag = json["tag_name"] as? String
        else { throw UpdateError.badResponse(status) }
        return tag
    }

    /// "v1.2.3" or "v1.2.3-beta.1"; nil for "dev" or anything else.
    nonisolated static func parse(_ tag: String) -> SemVer? {
        guard tag.hasPrefix("v") else { return nil }
        let body = tag.dropFirst()
        let pieces = body.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let parts = pieces[0].split(separator: ".", omittingEmptySubsequences: false)
        // Digits only: Int() would also accept a sign, such as "+1".
        guard parts.count == 3,
            parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
            let major = Int(parts[0]), let minor = Int(parts[1]), let patch = Int(parts[2])
        else { return nil }
        if pieces.count == 1 {
            return SemVer(major: major, minor: minor, patch: patch, beta: nil)
        }
        let pre = pieces[1]
        guard pre.hasPrefix("beta.") else { return nil }
        let num = pre.dropFirst(5)
        guard !num.isEmpty, num.allSatisfy(\.isASCII), num.allSatisfy(\.isNumber), let beta = Int(num) else {
            return nil
        }
        return SemVer(major: major, minor: minor, patch: patch, beta: beta)
    }

    /// Runs the installer of that exact tag. The LaunchAgent sets AbandonProcessGroup, so launchd
    /// lets the installer keep running after it stops this app to swap the bundle.
    private func install(_ tag: String) {
        let script = "https://raw.githubusercontent.com/\(Self.repository)/\(tag)/scripts/install.sh"
        let logsDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs")
        let log = logsDir.appendingPathComponent("dev.lucasvtiradentes.sleepless.update.log")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        // pipefail: a failed download must not look like an empty script that succeeded.
        process.arguments = ["-c", "set -o pipefail; curl -fsSL \"$SLEEPLESS_INSTALL_SCRIPT\" | /bin/bash"]
        var environment = ProcessInfo.processInfo.environment
        environment["SLEEPLESS_INSTALL_SCRIPT"] = script
        environment["SLEEPLESS_VERSION"] = tag
        process.environment = environment
        do {
            try FileManager.default.createDirectory(at: logsDir, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: log.path, contents: nil)
            let output = try FileHandle(forWritingTo: log)
            process.standardOutput = output
            process.standardError = output
            // Reached only when the installer fails before stopping this app, so the old version keeps running.
            process.terminationHandler = { [weak self] finished in
                guard finished.terminationStatus != 0 else { return }
                Task { @MainActor in
                    self?.updating = false
                    self?.alert(
                        "Update failed",
                        "Sleepless \(tag) could not be installed. See \(log.path) for details.")
                }
            }
            try process.run()
            updating = true
            Log.write("updating to \(tag)")
        } catch {
            alert("Could not start the update", error.localizedDescription)
        }
    }

    private func alert(_ title: String, _ message: String) {
        _ = confirm(title, message, button: nil)
    }

    /// A menu bar app is never frontmost, so activate it first or the alert opens behind other windows.
    private func confirm(_ title: String, _ message: String, button: String?) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        // The bundle has no icon file, so NSAlert would fall back to a generic app icon.
        alert.icon = NSImage(systemSymbolName: "cup.and.saucer.fill", accessibilityDescription: "Sleepless")
        alert.messageText = title
        alert.informativeText = message
        if let button {
            alert.addButton(withTitle: button)
            alert.addButton(withTitle: "Later")
        }
        return alert.runModal() == .alertFirstButtonReturn
    }
}
