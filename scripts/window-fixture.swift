import AppKit

@MainActor
final class Fixture: NSObject, NSApplicationDelegate {
    private var windows: [NSWindow] = []
    private var observedSplit = false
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
            let remaining = windows.first { !$0.isMiniaturized }
            if let remaining, remaining.frame.equalWithinRounding(to: area) {
                report("PASS minimize: \(remaining.frame) covers \(area)")
                timer?.invalidate()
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
