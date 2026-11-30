// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ApplicationServices
import TileLayout

@MainActor
final class WindowManager: NSObject {
    var enabled = true {
        didSet {
            guard oldValue != enabled else { return }
            if enabled { tick() } else { stopManaging() }
        }
    }
    var restore = true
    var gap: CGFloat = 8 {
        didSet {
            guard oldValue != gap else { return }
            blockedFrames.removeAll()
            mouseWasDown = false
        }
    }
    var direction = SplitDirection.automatic { didSet { if oldValue != direction { reflow() } } }

    private struct Display {
        let id: CGDirectDisplayID
        let bounds: CGRect
        let visible: CGRect
    }

    private struct Original {
        let window: AccessibleWindow
        let target: CGRect
        let lastPlaced: CGRect
    }

    private var layouts: [CGDirectDisplayID: Layout] = [:]
    private var savedLayouts: [CGDirectDisplayID: [Layout]] = [:]
    private var previous: [CGWindowID: AccessibleWindow] = [:]
    private var originals: [CGWindowID: Original] = [:]
    private var floating: [CGWindowID: AccessibleWindow] = [:]
    private var blockedFrames: [CGWindowID: CGRect] = [:]
    private var lastApp: NSRunningApplication?
    private var mouseWasDown = false
    private var settleUntil = Date.distantPast
    private var timer: Timer?

    func start() {
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(spaceChanged),
                                                         name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        timer = Timer.scheduledTimer(timeInterval: 0.10, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        timer?.tolerance = 0.01
        tick()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        stopManaging()
    }

    var focusedApplication: NSRunningApplication? {
        if let front = NSWorkspace.shared.frontmostApplication, front.activationPolicy == .regular,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier { lastApp = front }
        guard let lastApp, !lastApp.isTerminated else { return nil }
        return lastApp
    }

    var focusedWindow: AccessibleWindow? {
        guard AXIsProcessTrusted(), let pid = focusedApplication?.processIdentifier,
              let focused = AccessibilityWindows.focusedWindow(pid: pid) else { return nil }
        return previous.values.first { CFEqual($0.element, focused) }
    }

    func isFloating(_ window: AccessibleWindow) -> Bool { floating[window.id] != nil }

    func toggleFloating(_ window: AccessibleWindow) {
        if floating.removeValue(forKey: window.id) == nil {
            floating[window.id] = window
            restoreWindow(window)
        }
        blockedFrames.removeValue(forKey: window.id)
        tick()
    }

    func reflow() {
        layouts.removeAll()
        savedLayouts.removeAll()
        blockedFrames.removeAll()
        tick()
    }

    @objc private func spaceChanged() {
        for (display, layout) in layouts where !layout.ids.isEmpty {
            var saved = savedLayouts[display, default: []]
            let ids = Set(layout.ids)
            saved.removeAll { !$0.ids.allSatisfy { !ids.contains($0) } }
            saved.append(layout)
            savedLayouts[display] = Array(saved.suffix(12))
        }
        layouts.removeAll()
        blockedFrames.removeAll()
        settleUntil = Date().addingTimeInterval(0.6)
    }

    @objc private func screensChanged() {
        settleUntil = Date().addingTimeInterval(0.6)
        reflow()
    }

    @objc private func tick() {
        _ = focusedApplication
        guard timer != nil, enabled, AXIsProcessTrusted(), Date() >= settleUntil else { return }
        if CGEventSource.buttonState(.combinedSessionState, button: .left) {
            mouseWasDown = true
            return
        }
        guard let windows = AccessibilityWindows.visible(previous: previous), let primary = NSScreen.screens.first else { return }
        let didDrag = mouseWasDown
        mouseWasDown = false
        let displays = NSScreen.screens.compactMap { screen -> Display? in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            return Display(id: number.uint32Value, bounds: axRect(screen.frame, top: primary.frame.maxY),
                           visible: axRect(screen.visibleFrame, top: primary.frame.maxY))
        }
        guard !displays.isEmpty else { return }
        previous = Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0) })
        let livePIDs = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
        originals = originals.filter { isLive($0.value.window, pids: livePIDs) }
        floating = floating.filter { isLive($0.value, pids: livePIDs) }
        blockedFrames = blockedFrames.filter { previous[$0.key] != nil }
        var groups: [CGDirectDisplayID: [AccessibleWindow]] = [:]
        for window in windows {
            let best = displays.max { coverage(window.frame, in: $0.bounds) < coverage(window.frame, in: $1.bounds) }
            guard let best, coverage(window.frame, in: best.bounds) > 0 else { continue }
            groups[best.id, default: []].append(window)
        }
        let pointer = CGPoint(x: NSEvent.mouseLocation.x, y: primary.frame.maxY - NSEvent.mouseLocation.y)
        for display in displays {
            update(display, windows: groups[display.id, default: []], drop: didDrag ? pointer : nil)
        }
    }

    private func update(_ display: Display, windows: [AccessibleWindow], drop: CGPoint?) {
        let area = Layout.inset(display.visible, gap: gap)
        let candidates = windows.filter { floating[$0.id] == nil }
        let ids = Set(candidates.map(\.id))
        var layout = layouts[display.id] ?? takeSavedLayout(display.id, matching: ids) ?? Layout()
        for id in layout.ids where !ids.contains(id) { layout.remove(id) }
        if !layout.canFit(in: area, gap: gap) { layout = Layout() }
        let planned = layout.frames(in: area, gap: gap)
        for window in candidates {
            if let old = planned[window.id] {
                let lastPlaced = originals[window.id]?.lastPlaced ?? old
                if old.isNear(window.frame) || lastPlaced.isNear(window.frame) { continue }
                if window.frame.isNear(display.visible) && !old.isNear(display.visible) {
                    floating[window.id] = window
                    originals.removeValue(forKey: window.id)
                    layout.remove(window.id)
                } else if let drop {
                    if lastPlaced.size.isNear(window.frame.size) {
                        _ = layout.move(window.id, near: drop, in: area, gap: gap)
                    } else {
                        let resized = CGRect(x: old.minX + (window.frame.minX - lastPlaced.minX),
                                             y: old.minY + (window.frame.minY - lastPlaced.minY),
                                             width: old.width + (window.frame.width - lastPlaced.width),
                                             height: old.height + (window.frame.height - lastPlaced.height))
                        _ = layout.resize(window.id, to: resized, in: area, gap: gap)
                    }
                }
            } else if blockedFrames[window.id] == nil {
                _ = layout.insert(window.id, in: area, gap: gap, direction: direction)
            }
        }

        var observed = Dictionary(uniqueKeysWithValues: candidates.map { ($0.id, $0.frame) })
        for _ in candidates {
            let frames = layout.frames(in: area, gap: gap)
            var failed = false
            for window in candidates {
                guard let frame = frames[window.id] else { continue }
                let snapshot = originals[window.id]
                let current = observed[window.id]
                if let snapshot, let current, snapshot.target == frame, snapshot.lastPlaced.isNear(current) { continue }
                let original = snapshot?.window ?? window
                if let placed = window.place(in: frame, from: current, fittingTile: true) {
                    observed[window.id] = placed
                    originals[window.id] = Original(window: original, target: frame, lastPlaced: placed)
                } else {
                    _ = window.place(in: original.frame)
                    originals.removeValue(forKey: window.id)
                    blockedFrames[window.id] = frame
                    layout.remove(window.id)
                    failed = true
                }
            }
            if !failed { break }
        }
        layouts[display.id] = layout.ids.isEmpty ? nil : layout
    }

    private func takeSavedLayout(_ display: CGDirectDisplayID, matching ids: Set<CGWindowID>) -> Layout? {
        guard var saved = savedLayouts[display],
              let index = saved.indices.reversed().max(by: { overlap(saved[$0], ids) < overlap(saved[$1], ids) }),
              overlap(saved[index], ids) > 0 else { return nil }
        let layout = saved.remove(at: index)
        savedLayouts[display] = saved
        return layout
    }

    private func overlap(_ layout: Layout, _ ids: Set<CGWindowID>) -> Int { ids.intersection(layout.ids).count }

    private func isLive(_ window: AccessibleWindow, pids: Set<pid_t>) -> Bool {
        if let current = previous[window.id] { return CFEqual(current.element, window.element) }
        var pid: pid_t = 0
        return AXUIElementGetPid(window.element, &pid) == .success && pids.contains(pid)
            && AccessibilityWindows.frame(of: window.element) != nil
    }

    private func restoreWindow(_ window: AccessibleWindow) {
        guard let original = originals.removeValue(forKey: window.id), CFEqual(window.element, original.window.element),
              let frame = AccessibilityWindows.frame(of: window.element), frame.isNear(original.lastPlaced) else { return }
        _ = window.place(in: original.window.frame)
    }

    private func stopManaging() {
        if restore && AXIsProcessTrusted() {
            for item in Array(originals.values) { restoreWindow(item.window) }
        }
        originals.removeAll()
        layouts.removeAll()
        savedLayouts.removeAll()
        previous.removeAll()
        blockedFrames.removeAll()
        mouseWasDown = false
    }

    private func axRect(_ rect: CGRect, top: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
    }

    private func coverage(_ rect: CGRect, in bounds: CGRect) -> CGFloat {
        let intersection = rect.intersection(bounds)
        return intersection.isNull ? 0 : intersection.width * intersection.height
    }
}
