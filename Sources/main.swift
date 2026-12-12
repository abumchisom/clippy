import AppKit
import SwiftUI
import Carbon.HIToolbox
import ServiceManagement

final class ClipPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static var shared: AppDelegate!
    let store = ClipStore.shared
    var panel: ClipPanel?
    var statusItem: NSStatusItem!
    var hotKey: EventHotKeyRef?
    var askedAX = false

    func applicationDidFinishLaunching(_ n: Notification) {
        AppDelegate.shared = self
        store.start()
        setupStatusItem()
        registerHotKey()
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
    }

    // MARK: Panel
    func toggle() { if panel?.isVisible == true { hide() } else { show() } }

    func show() {
        let p = panel ?? makePanel()
        panel = p
        let view = PanelView(store: store, onPick: { [weak self] in self?.pick($0) }, onClose: { [weak self] in self?.hide() })
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 440, height: 580)
        p.contentView = host
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let f = screen?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: f.midX - 220, y: f.midY - 290))
        }
        p.makeKeyAndOrderFront(nil)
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
    @objc func quit() { NSApp.terminate(nil) }
    @objc func toggleLogin() {
        let s = SMAppService.mainApp
        do { if s.status == .enabled { try s.unregister() } else { try s.register() } } catch { NSSound.beep() }
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(withTitle: "Show Clipboard   ⌃⌘V", action: #selector(showAction), keyEquivalent: "").target = self
        menu.addItem(.separator())
        let pause = menu.addItem(withTitle: "Pause capturing", action: #selector(togglePause), keyEquivalent: "")
        pause.target = self; pause.state = store.paused ? .on : .off
        menu.addItem(withTitle: "Clear history (keep pins)", action: #selector(clearAction), keyEquivalent: "").target = self
        let login = menu.addItem(withTitle: "Launch at login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self; login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Clippy", action: #selector(quit), keyEquivalent: "q").target = self
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
