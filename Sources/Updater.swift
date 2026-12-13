import AppKit
import CryptoKit

struct ReleaseManifest: Codable {
    let version: String
    let build: Int
    let zip_url: String
    let sha256: String
    let notes: String?
}

/// 100% local privacy: never uploads any data. Only performs a read-only GET
/// against the static GitHub Pages version.json manifest to fetch signed app updates.
final class Updater: ObservableObject {
    static let shared = Updater()

    static let currentVersion: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.2.0"
    static let currentBuild: Int = Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "3") ?? 3
    static let manifestURL = URL(string: "https://abumchisom.github.io/clippy/version.json")!

    @Published var statusText: String = "v\(Updater.currentVersion) · Up to date"
    @Published var availableRelease: ReleaseManifest?
    @Published var isUpdating: Bool = false

    var autoUpdateEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: "autoUpdateEnabled") == nil { return true }
            return UserDefaults.standard.bool(forKey: "autoUpdateEnabled")
        }
        set {
            UserDefaults.standard.set(newValue, forKey: "autoUpdateEnabled")
            objectWillChange.send()
        }
    }

    private var timer: Timer?

    func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            self?.checkForUpdates(userInitiated: false)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            self?.checkForUpdates(userInitiated: false)
        }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }

    func checkForUpdates(userInitiated: Bool) {
        guard !isUpdating else { return }
        if userInitiated {
            DispatchQueue.main.async {
                self.statusText = "Checking for updates…"
                ClipStore.shared.flash("Checking for updates…")
            }
        }

        var req = URLRequest(url: Self.manifestURL)
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.timeoutInterval = 15

        URLSession.shared.dataTask(with: req) { [weak self] data, resp, err in
            guard let self else { return }
            guard err == nil,
                  let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  let data,
                  let manifest = try? JSONDecoder().decode(ReleaseManifest.self, from: data) else {
                DispatchQueue.main.async {
                    self.statusText = "v\(Self.currentVersion)"
                    if userInitiated {
                        ClipStore.shared.flash("Couldn't reach update server.")
                    }
                }
                return
            }

            let newer = manifest.build > Self.currentBuild || Self.isVersionNewer(manifest.version, than: Self.currentVersion)
            DispatchQueue.main.async {
                if newer {
                    self.availableRelease = manifest
                    self.statusText = "Update available: v\(manifest.version)"
                    if self.autoUpdateEnabled || userInitiated {
                        self.downloadAndInstall(manifest, userInitiated: userInitiated)
                    } else {
                        ClipStore.shared.flash("Clippy v\(manifest.version) is available!")
                    }
                } else {
                    self.availableRelease = nil
                    self.statusText = "v\(Self.currentVersion) · Up to date"
                    if userInitiated {
                        ClipStore.shared.flash("Clippy v\(Self.currentVersion) is up to date!")
                    }
                }
            }
        }.resume()
    }

    func downloadAndInstall(_ manifest: ReleaseManifest, userInitiated: Bool) {
        guard !isUpdating, let url = URL(string: manifest.zip_url) else { return }
        isUpdating = true
        statusText = "Downloading v\(manifest.version)…"
        if userInitiated { ClipStore.shared.flash("Downloading Clippy v\(manifest.version)…") }

        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.timeoutInterval = 60

        URLSession.shared.dataTask(with: req) { [weak self] data, resp, err in
            guard let self else { return }
            guard err == nil,
                  let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  let data else {
                DispatchQueue.main.async {
                    self.isUpdating = false
                    self.statusText = "Update failed (network)"
                    if userInitiated { ClipStore.shared.flash("Update download failed.") }
                }
                return
            }

            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard digest.lowercased() == manifest.sha256.lowercased() else {
                DispatchQueue.main.async {
                    self.isUpdating = false
                    self.statusText = "Update blocked (checksum mismatch)"
                    ClipStore.shared.flash("Update aborted: SHA-256 verification failed.")
                }
                return
            }

            let fm = FileManager.default
            let stageDir = fm.temporaryDirectory.appendingPathComponent("clippy-ota-\(UUID().uuidString)", isDirectory: true)
            do {
                try fm.createDirectory(at: stageDir, withIntermediateDirectories: true)
                let zipFile = stageDir.appendingPathComponent("Clippy-macOS.zip")
                try data.write(to: zipFile, options: .atomic)

                let ditto = Process()
                ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                ditto.arguments = ["-x", "-k", zipFile.path, stageDir.path]
                try ditto.run()
                ditto.waitUntilExit()

                let newApp = stageDir.appendingPathComponent("Clippy.app")
                guard ditto.terminationStatus == 0, fm.fileExists(atPath: newApp.path) else {
                    throw NSError(domain: "ClippyOTA", code: 2)
                }

                let xattr = Process()
                xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
                xattr.arguments = ["-cr", newApp.path]
                try? xattr.run()
                xattr.waitUntilExit()

                let targetPath = Self.installTargetPath()
                let pid = ProcessInfo.processInfo.processIdentifier

                let script = """
                while kill -0 \(pid) 2>/dev/null; do sleep 0.15; done
                rm -rf "\(targetPath)"
                cp -R "\(newApp.path)" "\(targetPath)"
                xattr -cr "\(targetPath)" 2>/dev/null || true
                rm -rf "\(stageDir.path)"
                open "\(targetPath)"
                """

                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/bin/sh")
                proc.arguments = ["-c", script]
                try proc.run()

                DispatchQueue.main.async {
                    ClipStore.shared.flash("Updating to v\(manifest.version)…")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        NSApp.terminate(nil)
                    }
                }
            } catch {
                try? fm.removeItem(at: stageDir)
                DispatchQueue.main.async {
                    self.isUpdating = false
                    self.statusText = "Update failed"
                    if userInitiated { ClipStore.shared.flash("Could not install update.") }
                }
            }
        }.resume()
    }

    static func installTargetPath() -> String {
        let current = Bundle.main.bundlePath
        if current.hasSuffix(".app") && !current.hasPrefix("/Volumes/") {
            return current
        }
        return "/Applications/Clippy.app"
    }

    static func isVersionNewer(_ remote: String, than local: String) -> Bool {
        let r = remote.split(separator: ".").compactMap { Int($0) }
        let l = local.split(separator: ".").compactMap { Int($0) }
        let count = max(r.count, l.count)
        for i in 0..<count {
            let rv = i < r.count ? r[i] : 0
            let lv = i < l.count ? l[i] : 0
            if rv != lv { return rv > lv }
        }
        return false
    }
}

/// Manages the permanent `ClippyHelper` shortcut daemon (`local.chisom.clippy.helper`),
/// which stays alive in the background with `KeepAlive = true` so ⌃⌘V ALWAYS summons Clippy
/// even after the user clicks "Quit Clippy" (just like ⌘Space triggers Spotlight).
enum HelperAgentManager {
    static let label = "local.chisom.clippy.helper"
    static let helperBundleID = "local.chisom.clippy.helper"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var helperExecutablePath: String {
        let appBase = FileManager.default.fileExists(atPath: "/Applications/Clippy.app/Contents/Helpers/ClippyHelper.app/Contents/MacOS/ClippyHelper")
            ? "/Applications/Clippy.app"
            : Bundle.main.bundlePath
        return "\(appBase)/Contents/Helpers/ClippyHelper.app/Contents/MacOS/ClippyHelper"
    }

    static var isHelperRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: helperBundleID).isEmpty
    }

    static func ensureRunning() {
        guard !Bundle.main.bundlePath.hasPrefix("/Volumes/") else { return }
        let execPath = helperExecutablePath
        guard FileManager.default.fileExists(atPath: execPath) else { return }

        let dir = plistURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(label)</string>
            <key>ProgramArguments</key>
            <array>
                <string>\(execPath)</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
            <key>KeepAlive</key>
            <true/>
            <key>ProcessType</key>
            <string>Interactive</string>
        </dict>
        </plist>
        """

        let existing = try? String(contentsOf: plistURL, encoding: .utf8)
        let plistChanged = existing != xml
        if plistChanged {
            try? xml.write(to: plistURL, atomically: true, encoding: .utf8)
        }

        let lastHelperBuild = UserDefaults.standard.integer(forKey: "helperInstalledBuild")
        let needsReload = plistChanged || lastHelperBuild != Updater.currentBuild || !isHelperRunning

        if needsReload {
            let uid = getuid()
            if isHelperRunning {
                runLaunchctl(["bootout", "gui/\(uid)/\(label)"])
                Thread.sleep(forTimeInterval: 0.15)
            }
            // RunAtLoad=true in the plist starts ClippyHelper immediately on bootstrap
            // (do NOT call kickstart -k right after bootstrap, which triggers launchd's 10s throttle!)
            runLaunchctl(["bootstrap", "gui/\(uid)", plistURL.path])
            UserDefaults.standard.set(Updater.currentBuild, forKey: "helperInstalledBuild")

            // Direct launch fallback in case launchd is delayed on a given macOS setup
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                if !isHelperRunning {
                    let helperAppURL = URL(fileURLWithPath: execPath)
                        .deletingLastPathComponent()
                        .deletingLastPathComponent()
                        .deletingLastPathComponent()
                    let cfg = NSWorkspace.OpenConfiguration()
                    cfg.activates = false
                    NSWorkspace.shared.openApplication(at: helperAppURL, configuration: cfg, completionHandler: nil)
                }
            }
        }
    }

    private static func runLaunchctl(_ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = args
        p.standardOutput = Pipe()
        p.standardError = Pipe()
        try? p.run()
        p.waitUntilExit()
    }
}

/// Optional login agent for showing Clippy's menu bar icon at login (NO KeepAlive,
/// so clicking "Quit Clippy" quits immediately and stays shut until ⌃⌘V wakes it).
enum LaunchAgentManager {
    static let label = "local.chisom.clippy"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static var executablePath: String {
        FileManager.default.fileExists(atPath: "/Applications/Clippy.app/Contents/MacOS/Clippy")
            ? "/Applications/Clippy.app/Contents/MacOS/Clippy"
            : (Bundle.main.executablePath ?? "/Applications/Clippy.app/Contents/MacOS/Clippy")
    }

    static func ensureDefaultEnabled() {
        guard !Bundle.main.bundlePath.hasPrefix("/Volumes/") else { return }
        if UserDefaults.standard.object(forKey: "launchAtLoginConfigured") == nil {
            UserDefaults.standard.set(true, forKey: "launchAtLoginConfigured")
            setEnabled(true)
        } else if isEnabled {
            // Rewrite plist without KeepAlive so Quit stays cleanly shut until ⌃⌘V
            writePlist()
        }
    }

    static func setEnabled(_ enabled: Bool) {
        if enabled {
            writePlist()
        } else {
            try? FileManager.default.removeItem(at: plistURL)
        }
    }

    private static func writePlist() {
        let dir = plistURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(label)</string>
            <key>ProgramArguments</key>
            <array>
                <string>\(executablePath)</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
            <key>ProcessType</key>
            <string>Interactive</string>
        </dict>
        </plist>
        """
        try? xml.write(to: plistURL, atomically: true, encoding: .utf8)
    }
}
