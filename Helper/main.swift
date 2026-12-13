import AppKit
import Carbon.HIToolbox

/// Tiny invisible background agent (`local.chisom.clippy.helper`) that owns the global ⌃⌘V shortcut 24/7.
/// - If Clippy is running: toggles Clippy's floating clipboard panel immediately.
/// - If Clippy was completely quit: launches Clippy on demand with `--show` (just like ⌘Space opens Spotlight)
///   and continues capturing clipboard items quietly while Clippy is shut so nothing is missed.
final class HelperDelegate: NSObject, NSApplicationDelegate {
    static var shared: HelperDelegate!
    static let mainBundleID = "local.chisom.clippy"

    var hotKey: EventHotKeyRef?
    private var pollTimer: Timer?
    private var suppressPollUntil: Date = .distantPast
    private let store = ClipStore.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        HelperDelegate.shared = self
        registerGlobalHotKey()
        startFallbackClipboardWatch()
    }

    private func isMainAppRunning() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: Self.mainBundleID).isEmpty
    }

    private func startFallbackClipboardWatch() {
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
            guard let self else { return }
            guard Date() > self.suppressPollUntil, !self.isMainAppRunning() else { return }
            let paused = UserDefaults(suiteName: Self.mainBundleID)?.bool(forKey: "pausedCapturing") ?? false
            if !paused {
                self.store.pollOnceFromHelper()
            }
        }
        if let pollTimer { RunLoop.main.add(pollTimer, forMode: .common) }
    }

    private func registerGlobalHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { HelperDelegate.shared.handleHotKey() }
            return noErr
        }, 1, &spec, nil, nil)

        RegisterEventHotKey(
            UInt32(kVK_ANSI_V),
            UInt32(controlKey | cmdKey),
            EventHotKeyID(signature: OSType(0x434C4950), id: 1),
            GetApplicationEventTarget(),
            0,
            &hotKey
        )
    }

    func handleHotKey() {
        if isMainAppRunning() {
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name("local.chisom.clippy.toggle"),
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
            return
        }

        // Main Clippy app is completely shut -> pause helper disk writes and wake Clippy right up!
        suppressPollUntil = Date().addingTimeInterval(4.0)
        guard let appURL = resolveMainAppURL() else { return }

        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = false
        cfg.arguments = ["--show"]
        NSWorkspace.shared.openApplication(at: appURL, configuration: cfg) { _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                DistributedNotificationCenter.default().postNotificationName(
                    Notification.Name("local.chisom.clippy.show"),
                    object: nil,
                    userInfo: nil,
                    deliverImmediately: true
                )
            }
        }
    }

    private func resolveMainAppURL() -> URL? {
        let helperBundle = Bundle.main.bundleURL
        let enclosingApp = helperBundle
            .deletingLastPathComponent() // Helpers
            .deletingLastPathComponent() // Contents
            .deletingLastPathComponent() // Clippy.app
        if enclosingApp.pathExtension == "app",
           FileManager.default.fileExists(atPath: enclosingApp.path) {
            return enclosingApp
        }
        let fallback = URL(fileURLWithPath: "/Applications/Clippy.app")
        return FileManager.default.fileExists(atPath: fallback.path) ? fallback : nil
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = HelperDelegate()
app.delegate = delegate
app.run()
