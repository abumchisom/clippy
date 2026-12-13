import AppKit
import SwiftUI
import Carbon.HIToolbox

final class ClipPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    // Intercept ⌘W while the popup is focused so it hides the popup cleanly
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command, let ch = event.charactersIgnoringModifiers?.lowercased(), ch == "w" {
            orderOut(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static var shared: AppDelegate!
    let store = ClipStore.shared
    let updater = Updater.shared
    var panel: ClipPanel?
    var statusItem: NSStatusItem!
    var fallbackHotKey: EventHotKeyRef?
    var askedAX = false

    private var hideMenuIcon: Bool {
        get { UserDefaults.standard.bool(forKey: "hideMenuBarIcon") }
        set {
            UserDefaults.standard.set(newValue, forKey: "hideMenuBarIcon")
            statusItem?.isVisible = !newValue
        }
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        AppDelegate.shared = self
        let shouldShowImmediately = CommandLine.arguments.contains("--show")

        // Single-instance guard: if another Clippy is already running, tell it to show and exit this extra copy
        if let bundleID = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if !others.isEmpty {
                if shouldShowImmediately {
                    DistributedNotificationCenter.default().postNotificationName(
                        Notification.Name("local.chisom.clippy.show"),
                        object: nil,
                        userInfo: nil,
                        deliverImmediately: true
                    )
                }
                NSApp.terminate(nil)
                return
            }
        }

        promptMoveFromDMGIfNeeded()
        LaunchAgentManager.ensureDefaultEnabled()
        HelperAgentManager.ensureRunning()
        registerDistributedListeners()

        store.start()
        setupStatusItem()
        updater.start()

        // Only register fallback hotkey inside Clippy when running uninstalled from a /Volumes DMG
        if Bundle.main.bundlePath.hasPrefix("/Volumes/") {
            registerFallbackHotKey()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                if !HelperAgentManager.isHelperRunning {
                    self?.registerFallbackHotKey()
                }
            }
        }

        if shouldShowImmediately {
            DispatchQueue.main.async { [weak self] in
                self?.show()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }

    private func registerDistributedListeners() {
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(
            self,
            selector: #selector(handleRemoteToggle),
            name: Notification.Name("local.chisom.clippy.toggle"),
            object: nil,
            suspensionBehavior: .deliverImmediately
        )
        dnc.addObserver(
            self,
            selector: #selector(handleRemoteShow),
            name: Notification.Name("local.chisom.clippy.show"),
            object: nil,
            suspensionBehavior: .deliverImmediately
        )
    }

    @objc private func handleRemoteToggle() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let hk = self.fallbackHotKey {
                UnregisterEventHotKey(hk)
                self.fallbackHotKey = nil
            }
            self.toggle()
        }
    }

    @objc private func handleRemoteShow() {
        DispatchQueue.main.async { [weak self] in self?.show() }
    }

    private func promptMoveFromDMGIfNeeded() {
        let path = Bundle.main.bundlePath
        guard path.hasPrefix("/Volumes/") else { return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Move Clippy to Applications?"
        alert.informativeText = "Moving Clippy to Applications enables the global ⌃⌘V shortcut to wake Clippy anytime—even after you quit it."
        alert.addButton(withTitle: "Move to Applications")
        alert.addButton(withTitle: "Not Now")
        if alert.runModal() == .alertFirstButtonReturn {
            let dest = "/Applications/Clippy.app"
            try? FileManager.default.removeItem(atPath: dest)
            if (try? FileManager.default.copyItem(atPath: path, toPath: dest)) != nil {
                let xattr = Process()
                xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
                xattr.arguments = ["-cr", dest]
                try? xattr.run()
                xattr.waitUntilExit()
                NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: dest), configuration: .init()) { _, _ in
                    DispatchQueue.main.async { NSApp.terminate(nil) }
                }
            }
        }
    }

    // MARK: Fallback Hotkey (used only if ClippyHelper isn't running)
    func registerFallbackHotKey() {
        guard fallbackHotKey == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { AppDelegate.shared.toggle() }
            return noErr
        }, 1, &spec, nil, nil)
        RegisterEventHotKey(UInt32(kVK_ANSI_V), UInt32(controlKey | cmdKey),
                            EventHotKeyID(signature: OSType(0x434C4950), id: 1),
                            GetApplicationEventTarget(), 0, &fallbackHotKey)
    }

    // MARK: Status item
    func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "list.clipboard", accessibilityDescription: "Clippy")
        let m = NSMenu()
        m.delegate = self
        statusItem.menu = m
        statusItem.isVisible = !hideMenuIcon
    }

    // MARK: Panel
    func toggle() { if panel?.isVisible == true { hide() } else { show() } }

    func show() {
        store.load() // Pick up anything ClippyHelper captured while Clippy was quit
        if let existing = panel, existing.isVisible {
            existing.orderFrontRegardless()
            existing.makeKeyAndOrderFront(nil)
            return
        }
        let p = panel ?? makePanel()
        panel = p
        let view = PanelView(
            store: store,
            onPick: { [weak self] in self?.pick($0) },
            onClose: { [weak self] in self?.hide() },
            onShowSettingsMenu: { [weak self] in self?.popUpSettingsFromPanel() }
        )
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 440, height: 580)
        p.contentView = host
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let f = screen?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: f.midX - 220, y: f.midY - 290))
        }
        p.orderFrontRegardless()
        p.makeKeyAndOrderFront(nil)
    }

    func popUpSettingsFromPanel() {
        guard let p = panel, let contentView = p.contentView else { return }
        let m = NSMenu()
        populateMenu(m)
        m.popUp(positioning: nil, at: NSPoint(x: contentView.bounds.maxX - 28, y: 28), in: contentView)
    }

    func makePanel() -> ClipPanel {
        let p = ClipPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 580),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isReleasedWhenClosed = false
        p.delegate = self
        return p
    }

    func hide() { panel?.orderOut(nil) }
    func windowDidResignKey(_ notification: Notification) { hide() }

    func pick(_ item: ClipItem) {
        store.copyToPasteboard(item)
        hide()
        if AXIsProcessTrusted() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { Self.sendPaste() }
        } else if !askedAX {
            askedAX = true
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        }
    }

    static func sendPaste() {
        let src = CGEventSource(stateID: .combinedSessionState)
        let down = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true)
        let up = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
        down?.flags = .maskCommand; up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap); up?.post(tap: .cghidEventTap)
    }

    @objc func showAction() { show() }
    @objc func togglePause() { store.paused.toggle() }
    @objc func clearAction() { store.clearUnpinned() }
    @objc func toggleLogin() {
        LaunchAgentManager.setEnabled(!LaunchAgentManager.isEnabled)
    }
    @objc func toggleMenuIcon() {
        let hiding = !hideMenuIcon
        hideMenuIcon = hiding
        if hiding {
            store.flash("Menu icon hidden — press ⌃⌘V anytime (⚙️ to restore)")
        } else {
            store.flash("Menu bar icon restored")
        }
    }
    @objc func checkUpdatesAction() {
        updater.checkForUpdates(userInitiated: true)
    }
    @objc func toggleAutoUpdate() {
        updater.autoUpdateEnabled.toggle()
    }
    @objc func quit() {
        // Quits Clippy immediately & cleanly; ClippyHelper stays listening so ⌃⌘V wakes Clippy anytime!
        NSApp.terminate(nil)
    }

    func populateMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(withTitle: "Show Clipboard   ⌃⌘V", action: #selector(showAction), keyEquivalent: "").target = self
        menu.addItem(.separator())

        let pause = menu.addItem(withTitle: "Pause capturing", action: #selector(togglePause), keyEquivalent: "")
        pause.target = self; pause.state = store.paused ? .on : .off

        menu.addItem(withTitle: "Clear history (keep pins)", action: #selector(clearAction), keyEquivalent: "").target = self

        let hideIcon = menu.addItem(withTitle: hideMenuIcon ? "Show menu bar icon" : "Hide menu bar icon", action: #selector(toggleMenuIcon), keyEquivalent: "")
        hideIcon.target = self

        let login = menu.addItem(withTitle: "Launch menu bar at login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self; login.state = LaunchAgentManager.isEnabled ? .on : .off

        menu.addItem(.separator())

        let verItem = NSMenuItem(title: "Clippy \(updater.statusText) · 100% Local", action: nil, keyEquivalent: "")
        verItem.isEnabled = false
        menu.addItem(verItem)

        let checkUpd = menu.addItem(withTitle: "Check for Updates…", action: #selector(checkUpdatesAction), keyEquivalent: "")
        checkUpd.target = self

        let autoUpd = menu.addItem(withTitle: "Auto-install OTA updates", action: #selector(toggleAutoUpdate), keyEquivalent: "")
        autoUpd.target = self; autoUpd.state = updater.autoUpdateEnabled ? .on : .off

        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Clippy", action: #selector(quit), keyEquivalent: "q").target = self
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        populateMenu(menu)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
