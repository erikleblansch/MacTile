import AppKit

@MainActor
final class Fixture: NSObject, NSApplicationDelegate {
    private var windows: [NSWindow] = []
    private var observedSplit = false
    private var observedMinimize = false
    private var terminalPID: pid_t?
    private var terminalTileTicks = 0
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let area = NSScreen.main?.visibleFrame else {
            NSApp.terminate(nil)
            return
        }
        for index in 0...1 {
            let window = NSWindow(contentRect: CGRect(x: area.minX + 50 + CGFloat(index * 70),
                                                       y: area.minY + 80 + CGFloat(index * 60), width: 280, height: 190),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            window.title = "MacTile fixture \(index + 1)"
            window.isReleasedWhenClosed = false
            window.makeKeyAndOrderFront(nil)
            windows.append(window)
        }
        NSApp.activate()
        timer = Timer.scheduledTimer(timeInterval: 0.2, target: self, selector: #selector(observe), userInfo: nil, repeats: true)
    }

    @objc private func observe() {
        guard windows.count == 2, let display = NSScreen.main?.visibleFrame else { return }
        let area = display.insetBy(dx: 8, dy: 8)
        let first = windows[0].frame
        let second = windows[1].frame
        if observedSplit {
            guard let remaining = windows.first(where: { !$0.isMiniaturized }) else { return }
            if observedMinimize {
                observeTerminal(beside: remaining.frame, in: area)
            } else if remaining.frame.equalWithinRounding(to: area) {
                observedMinimize = true
                report("PASS minimize: \(remaining.frame) covers \(area)")
                if ProcessInfo.processInfo.environment["MAC_TILE_TEST_TERMINAL"] == "true" {
                    launchTerminal()
                } else {
                    timer?.invalidate()
                }
            }
            return
        }

        let horizontal = area.width >= area.height
        let ordered = [first, second].sorted { horizontal ? $0.minX < $1.minX : $0.minY < $1.minY }
        let left = ordered[0]
        let right = ordered[1]
        let gap = horizontal ? right.minX - left.maxX : right.minY - left.maxY
        let even = horizontal ? abs(left.width - right.width) <= 2 : abs(left.height - right.height) <= 2
        guard abs(gap - 8) <= 2, even, left.union(right).equalWithinRounding(to: area) else { return }
        report("PASS split: \(first) and \(second) share \(area)")
        observedSplit = true
        windows[1].miniaturize(nil)
    }

    private func launchTerminal() {
        let workspace = NSWorkspace.shared
        guard let url = workspace.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
            report("FAIL: Apple Terminal is unavailable")
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        workspace.openApplication(at: url, configuration: configuration) { [weak self] application, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let application {
                    self.terminalPID = application.processIdentifier
                    self.report("Terminal PID: \(application.processIdentifier)")
                } else {
                    self.report("FAIL: could not launch Terminal: \(String(describing: error))")
                }
            }
        }
    }

    private func observeTerminal(beside sibling: CGRect, in area: CGRect) {
        guard let terminalPID, let primary = NSScreen.screens.first,
              let metadata = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]],
              let window = metadata.first(where: {
                  $0[kCGWindowOwnerPID as String] as? pid_t == terminalPID && $0[kCGWindowLayer as String] as? Int == 0
              }),
              let bounds = window[kCGWindowBounds as String] as? [String: Any],
              let measured = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return }
        let tile = CGRect(x: sibling.maxX + 8, y: primary.frame.maxY - area.maxY,
                          width: area.maxX - sibling.maxX - 8, height: area.height)
        let halfWidth = floor((area.width - 8) / 2)
        guard abs(sibling.minX - area.minX) <= 2, abs(sibling.minY - area.minY) <= 2,
              abs(sibling.height - area.height) <= 2, abs(sibling.width - halfWidth) <= 24,
              abs(measured.minX - tile.minX) <= 2, abs(measured.maxX - area.maxX) <= 2,
              abs(measured.midY - tile.midY) <= 2,
              (tile.height - 24...tile.height + 2).contains(measured.height) else {
            terminalTileTicks = 0
            return
        }
        terminalTileTicks += 1
        if terminalTileTicks == 3 {
            report("PASS terminal: \(measured) fits \(tile) beside \(sibling)")
            timer?.invalidate()
        }
    }

    private func report(_ value: String) { FileHandle.standardOutput.write(Data((value + "\n").utf8)) }
}

private extension CGRect {
    func equalWithinRounding(to other: CGRect) -> Bool {
        abs(minX - other.minX) <= 2 && abs(minY - other.minY) <= 2
            && abs(width - other.width) <= 2 && abs(height - other.height) <= 2
    }
}

@main
struct FixtureApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let fixture = Fixture()
        app.setActivationPolicy(.regular)
        app.delegate = fixture
        withExtendedLifetime(fixture) { app.run() }
    }
}
