import AppKit
import SwiftUI
import Carbon.HIToolbox

final class ClipPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    // Intercept ⌘W and ⌘Q while the popup is focused so closing it hides the popup
    // instead of terminating the background ⌃⌘V clipboard agent.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command, let ch = event.charactersIgnoringModifiers?.lowercased(), (ch == "w" || ch == "q") {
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
    var hotKey: EventHotKeyRef?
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

        // Prevent duplicate instances: if another Clippy is already running, quit this extra copy.
        if let bundleID = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if !others.isEmpty {
                NSApp.terminate(nil)
                return
            }
        }

        promptMoveFromDMGIfNeeded()
        LaunchAgentManager.ensureDefaultEnabled()
        store.start()
        setupStatusItem()
        registerHotKey()
        updater.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }

    // If user launched Clippy straight from the mounted .dmg (/Volumes/Clippy),
    // closing/ejecting the .dmg icon would kill Clippy. Offer 1-click install to /Applications.
    private func promptMoveFromDMGIfNeeded() {
        let path = Bundle.main.bundlePath
        guard path.hasPrefix("/Volumes/") else { return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Move Clippy to Applications?"
        alert.informativeText = "Clippy is running from a mounted disk image. Moving it to Applications keeps ⌃⌘V working even after you close or eject the installer."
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

    // MARK: Hotkey  (⌃⌘V)
    func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { AppDelegate.shared.toggle() }
            return noErr
        }, 1, &spec, nil, nil)
        RegisterEventHotKey(UInt32(kVK_ANSI_V), UInt32(controlKey | cmdKey),
                            EventHotKeyID(signature: OSType(0x434C4950), id: 1),
                            GetApplicationEventTarget(), 0, &hotKey)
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
    @objc func quitAction() {
        hide()
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Stop Clippy Background Shortcut (⌃⌘V)?"
        alert.informativeText = "Quitting stops clipboard capture and ⌃⌘V until you reopen Clippy.\n\nIf you just want the icon out of your menu bar, choose \"Hide Menu Icon\" instead—⌃⌘V will stay active!"
        alert.addButton(withTitle: "Hide Menu Icon (Keep ⌃⌘V)")
        alert.addButton(withTitle: "Quit Completely")
        alert.addButton(withTitle: "Cancel")
        let res = alert.runModal()
        if res == .alertFirstButtonReturn {
            hideMenuIcon = true
        } else if res == .alertSecondButtonReturn {
            // Unload LaunchAgent KeepAlive only if user deliberately quits; it will still start next login if enabled.
            NSApp.terminate(nil)
        }
    }

    func populateMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(withTitle: "Show Clipboard   ⌃⌘V", action: #selector(showAction), keyEquivalent: "").target = self
        menu.addItem(.separator())

        let pause = menu.addItem(withTitle: "Pause capturing", action: #selector(togglePause), keyEquivalent: "")
        pause.target = self; pause.state = store.paused ? .on : .off

        menu.addItem(withTitle: "Clear history (keep pins)", action: #selector(clearAction), keyEquivalent: "").target = self

        let hideIcon = menu.addItem(withTitle: hideMenuIcon ? "Show menu bar icon" : "Hide menu bar icon (keep ⌃⌘V active)", action: #selector(toggleMenuIcon), keyEquivalent: "")
        hideIcon.target = self

        let login = menu.addItem(withTitle: "Always run in background (Launch at login)", action: #selector(toggleLogin), keyEquivalent: "")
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
        menu.addItem(withTitle: "Quit Clippy…", action: #selector(quitAction), keyEquivalent: "").target = self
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
