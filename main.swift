import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let engine = DS4Engine()
    var mainWindow: NSWindow?
    var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)

        setupMenuBar()
        setupMainWindow()

        engine.onStatusChange = { [weak self] in
            DispatchQueue.main.async {
                self?.updateStatusMenu()
            }
        }
        updateStatusMenu()

        // Prompt macOS Accessibility once on first launch if not already trusted
        if !engine.isAccessibilityTrusted {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        engine.stop()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // Hide window instead of quitting so DS4 mapping keeps running in the background!
        sender.orderOut(nil)
        return false
    }

    private func setupMainWindow() {
        let rootView = ContentView(engine: engine)
        let hosting = NSHostingController(rootView: rootView)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 650, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "DS4KeyMapper"
        window.contentViewController = hosting
        window.center()
        window.delegate = self
        window.isReleasedWhenClosed = false
        self.mainWindow = window
        showMainWindow()
    }

    @objc func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        mainWindow?.makeKeyAndOrderFront(nil)
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateStatusMenu()
    }

    private func updateStatusMenu() {
        guard let item = statusItem else { return }
        if let button = item.button {
            let connected = engine.connectedControllerName != nil
            let symbolName = connected && engine.isEnabled ? "gamecontroller.fill" : "gamecontroller"
            button.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "DS4KeyMapper")
            button.title = engine.isEnabled ? "" : " OFF"
        }

        let menu = NSMenu()
        let statusTitle = engine.connectedControllerName ?? "No DS4 Connected"
        let statusEntry = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        statusEntry.isEnabled = false
        menu.addItem(statusEntry)

        if let batText = engine.batteryStatusText {
            let batEntry = NSMenuItem(title: "Battery: \(batText)", action: nil, keyEquivalent: "")
            batEntry.isEnabled = false
            menu.addItem(batEntry)
        }

        menu.addItem(NSMenuItem.separator())

        let toggleItem = NSMenuItem(
            title: engine.isEnabled ? "Pause Mapping" : "Enable Mapping",
            action: #selector(toggleEnabled),
            keyEquivalent: ""
        )
        toggleItem.target = self
        menu.addItem(toggleItem)

        let openItem = NSMenuItem(title: "Open Remapper Window", action: #selector(showMainWindow), keyEquivalent: "o")
        openItem.target = self
        menu.addItem(openItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "Quit DS4KeyMapper", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
    }

    @objc private func toggleEnabled() {
        engine.isEnabled.toggle()
        engine.refreshSnapshot()
    }

    @objc private func quitApp() {
        engine.stop()
        NSApp.terminate(nil)
    }
}

// Entry point
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
