import AppKit
import ApplicationServices
import TileLayout

@MainActor
final class StatusMenu: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let manager = WindowManager()
    private let preferences = UserDefaults.standard
    private let menu = NSMenu()
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        preferences.register(defaults: ["enabled": true, "restore": true, "gap": 8,
                                        "direction": SplitDirection.automatic.rawValue])
        manager.restore = preferences.bool(forKey: "restore")
        manager.gap = CGFloat(preferences.integer(forKey: "gap"))
        manager.direction = SplitDirection(rawValue: preferences.string(forKey: "direction") ?? "") ?? .automatic
        manager.enabled = preferences.bool(forKey: "enabled")
        menu.delegate = self
        menu.autoenablesItems = false
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            if let url = Bundle.main.url(forResource: "MacTileMenuTemplate", withExtension: "pdf"),
               let icon = NSImage(contentsOf: url) {
                icon.size = NSSize(width: 18, height: 18)
                icon.isTemplate = true
                button.image = icon
            } else {
                button.image = NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: "MacTile")
            }
            if button.image == nil { button.title = "MT" }
            button.toolTip = "MacTile"
            button.setAccessibilityLabel("MacTile")
        }
        item.menu = menu
        statusItem = item
        manager.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        manager.stop()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let trusted = AXIsProcessTrusted()
        if !trusted {
            menu.addItem(item("Grant Accessibility Access…", action: #selector(openAccessibility)))
            menu.addItem(.separator())
        }
        menu.addItem(item("Automatic Tiling", action: #selector(toggleTiling), checked: manager.enabled))
        let gaps = [0, 4, 8, 12, 16, 24, 32].map { amount -> NSMenuItem in
            let result = item("\(amount) pt", action: #selector(setGap), checked: Int(manager.gap) == amount)
            result.tag = amount
            return result
        }
        menu.addItem(submenu("Window Gaps", choices: gaps))
        let options: [(SplitDirection, String)] = [(.automatic, "Automatic"), (.sideBySide, "Side by Side"), (.stacked, "Stacked")]
        menu.addItem(submenu("Split Direction", choices: options.map { direction, title in
            let result = item(title, action: #selector(setDirection), checked: manager.direction == direction)
            result.representedObject = direction.rawValue
            return result
        }))
        let window = manager.enabled ? manager.focusedWindow : nil
        let isFloating = window.map(manager.isFloating) ?? false
        let float = item("Float Focused Window", action: #selector(floatWindow),
                         checked: isFloating, enabled: window != nil)
        float.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: "Warning")
        float.representedObject = window
        menu.addItem(float)
        menu.addItem(item("Reflow Windows", action: #selector(reflow), enabled: manager.enabled && trusted))
        menu.addItem(item("Restore Windows When Tiling Stops", action: #selector(toggleRestore), checked: manager.restore))
        menu.addItem(.separator())
        let app = manager.focusedApplication
        let newWindow = item(app?.localizedName.map { "New Window in \($0)" } ?? "New Window",
                             action: #selector(openNewWindow), enabled: trusted && app != nil)
        newWindow.representedObject = app
        menu.addItem(newWindow)
        menu.addItem(.separator())
        let quit = item("Quit MacTile", action: #selector(quit))
        quit.keyEquivalent = "q"
        menu.addItem(quit)
    }

    private func item(_ title: String, action: Selector, checked: Bool = false, enabled: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = checked ? .on : .off
        item.isEnabled = enabled
        return item
    }

    private func submenu(_ title: String, choices: [NSMenuItem]) -> NSMenuItem {
        let selection = choices.first { $0.state == .on }
        let label = selection.map { "\(title) (\($0.title))" } ?? title
        let item = NSMenuItem(title: label, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        menu.autoenablesItems = false
        choices.forEach(menu.addItem)
        item.submenu = menu
        return item
    }

    @objc private func openAccessibility() {
        let prompt = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(prompt)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleTiling() {
        manager.enabled.toggle()
        preferences.set(manager.enabled, forKey: "enabled")
    }

    @objc private func toggleRestore() {
        manager.restore.toggle()
        preferences.set(manager.restore, forKey: "restore")
    }

    @objc private func setGap(_ item: NSMenuItem) {
        manager.gap = CGFloat(item.tag)
        preferences.set(item.tag, forKey: "gap")
    }

    @objc private func setDirection(_ item: NSMenuItem) {
        guard let value = item.representedObject as? String, let direction = SplitDirection(rawValue: value) else { return }
        manager.direction = direction
        preferences.set(value, forKey: "direction")
    }

    @objc private func floatWindow(_ item: NSMenuItem) {
        if let window = item.representedObject as? AccessibleWindow { manager.toggleFloating(window) }
    }

    @objc private func openNewWindow(_ item: NSMenuItem) {
        guard let app = item.representedObject as? NSRunningApplication else { return }
        DispatchQueue.main.async {
            if !AccessibilityWindows.openNewWindow(in: app) { NSSound.beep() }
        }
    }

    @objc private func reflow() { manager.reflow() }
    @objc private func quit() { NSApp.terminate(nil) }

}
