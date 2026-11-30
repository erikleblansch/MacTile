// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ApplicationServices
import TileLayout

@MainActor
final class WindowManager: NSObject {
    var enabled = true {
        didSet {
            guard oldValue != enabled else { return }
            if enabled { scanNow() } else { stopManaging() }
        }
    }
    var restore = true
    var gap: CGFloat = 8 {
        didSet {
            guard oldValue != gap else { return }
            blockedWindows.removeAll()
            mouseWasDown = false
            nextAXScan = 0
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
    private var savedLayouts: [CGDirectDisplayID: SpaceLayouts] = [:]
    private var layoutMembers: [CGDirectDisplayID: Set<CGWindowID>] = [:]
    private var previous: [CGWindowID: AccessibleWindow] = [:]
    private var originals: [CGWindowID: Original] = [:]
    private var floating: [CGWindowID: AccessibleWindow] = [:]
    private var blockedWindows: Set<CGWindowID> = []
    private var minimumSizes: [CGWindowID: CGSize] = [:]
    private var lastApp: NSRunningApplication?
    private var mouseWasDown = false
    private var settleUntil: TimeInterval = 0
    private var spaceArrivalDeadline: TimeInterval = 0
    private var pendingDeparture: (ids: Set<CGWindowID>, since: TimeInterval)?
    private var timer: Timer?
    private var scanScheduled = false
    private var nextObserverRefresh: TimeInterval = 0
    private var nextAXScan: TimeInterval = 0
    private var axCatchupUntil: TimeInterval = 0
    private var lastSnapshot: [AccessibilityWindows.VisibleWindow]?
    private let spotlightReopen = SpotlightReopen()
    private lazy var windowNotifications = WindowNotifications { [weak self] in self?.scheduleScan() }

    func start() {
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(spaceChanged),
                                                         name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(applicationActivated),
                                                         name: NSWorkspace.didActivateApplicationNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        timer = Timer.scheduledTimer(timeInterval: 0.05, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        timer?.tolerance = 0.005
        applicationActivated()
        scanNow()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        windowNotifications.stop()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        stopManaging()
    }

    var focusedApplication: NSRunningApplication? {
        applicationActivated()
        guard let lastApp, !lastApp.isTerminated else { return nil }
        return lastApp
    }

    @objc private func applicationActivated() {
        if let front = NSWorkspace.shared.frontmostApplication, front.activationPolicy == .regular,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier { lastApp = front }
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
        blockedWindows.remove(window.id)
        scanNow()
    }

    func reflow() {
        layouts.removeAll()
        savedLayouts.removeAll()
        layoutMembers.removeAll()
        blockedWindows.removeAll()
        scanNow()
    }

    @objc private func spaceChanged() {
        layouts.removeAll()
        layoutMembers.removeAll()
        suspendDuringTransition()
        spaceArrivalDeadline = settleUntil + 0.8
    }

    @objc private func screensChanged() {
        suspendDuringTransition()
    }

    private func suspendDuringTransition() {
        settleUntil = ProcessInfo.processInfo.systemUptime + 0.6
        pendingDeparture = nil
        mouseWasDown = false
        blockedWindows.removeAll()
        lastSnapshot = nil
        nextAXScan = 0
        axCatchupUntil = 0
    }

    private func scheduleScan() {
        guard enabled, !scanScheduled else { return }
        scanScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.scanScheduled = false
            let before = Set(self.previous.keys)
            self.scanNow()
            if Set(self.previous.keys) == before {
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(16)) { [weak self] in
                    self?.scanNow()
                }
            }
        }
    }

    private func scanNow() {
        nextAXScan = 0
        tick()
    }

    @objc private func tick() {
        guard timer != nil, enabled else { return }
        guard AXIsProcessTrusted() else {
            spotlightReopen.stop()
            nextAXScan = 0
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard now >= settleUntil else { return }
        if now >= nextObserverRefresh {
            nextObserverRefresh = now + 2
            spotlightReopen.startIfNeeded()
            windowNotifications.update(apps: NSWorkspace.shared.runningApplications)
        }
        if CGEventSource.buttonState(.combinedSessionState, button: .left) {
            mouseWasDown = true
            return
        }
        guard let snapshot = AccessibilityWindows.snapshot() else { return }
        let changed = snapshot != lastSnapshot
        if changed {
            if let lastSnapshot, !snapshot.elementsEqual(lastSnapshot, by: { $0.id == $1.id }) {
                axCatchupUntil = now + 0.25
            }
            lastSnapshot = snapshot
        }
        let departureIsDue = pendingDeparture.map { now - $0.since >= 0.25 } ?? false
        guard changed || now >= nextAXScan || now < axCatchupUntil || departureIsDue || mouseWasDown else { return }
        nextAXScan = now + 0.75
        let windows = AccessibilityWindows.visible(in: snapshot, previous: previous)
        guard let primary = NSScreen.screens.first else { return }
        let ids = Set(windows.map(\.id))
        if !layouts.isEmpty, !Set(previous.keys).isSubset(of: ids) {
            if pendingDeparture?.ids != ids { pendingDeparture = (ids, now) }
            guard let pendingDeparture, now - pendingDeparture.since >= 0.25 else { return }
        }
        let displays = NSScreen.screens.compactMap { screen -> Display? in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            return Display(id: number.uint32Value, bounds: axRect(screen.frame, top: primary.frame.maxY),
                           visible: axRect(screen.visibleFrame, top: primary.frame.maxY))
        }
        guard !displays.isEmpty else { return }
        var groups: [CGDirectDisplayID: [AccessibleWindow]] = [:]
        for window in windows {
            let best = displays.max { coverage(window.frame, in: $0.bounds) < coverage(window.frame, in: $1.bounds) }
            guard let best, coverage(window.frame, in: best.bounds) > 0 else { continue }
            groups[best.id, default: []].append(window)
        }
        if now < spaceArrivalDeadline {
            let awaitingAccessibility = snapshot.contains { !ids.contains($0.id) && originals[$0.id] != nil }
            let partialLayout = groups.contains { display, windows in
                let members = Set(windows.filter { floating[$0.id] == nil }.map(\.id))
                return savedLayouts[display]?.isPartialMatch(members) == true
            }
            if groups.isEmpty || awaitingAccessibility || partialLayout {
                nextAXScan = 0
                return
            }
        } else {
            spaceArrivalDeadline = 0
        }
        pendingDeparture = nil
        let didDrag = mouseWasDown
        mouseWasDown = false
        previous = Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0) })
        let livePIDs = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
        originals = originals.filter { isLive($0.value.window, pids: livePIDs) }
        floating = floating.filter { isLive($0.value, pids: livePIDs) }
        blockedWindows.formIntersection(ids)
        minimumSizes = minimumSizes.filter { ids.contains($0.key) }
        let pointer = CGPoint(x: NSEvent.mouseLocation.x, y: primary.frame.maxY - NSEvent.mouseLocation.y)
        for display in displays {
            update(display, windows: groups[display.id, default: []], drop: didDrag ? pointer : nil)
        }
    }

    private func update(_ display: Display, windows: [AccessibleWindow], drop: CGPoint?) {
        let area = Layout.inset(display.visible, gap: gap)
        let candidates = windows.filter { floating[$0.id] == nil }
        let ids = Set(candidates.map(\.id))
        var layout = layouts[display.id] ?? savedLayouts[display.id]?.bestMatch(ids) ?? Layout()
        if layoutMembers[display.id] != ids {
            blockedWindows.subtract(ids)
            if let saved = savedLayouts[display.id], let exact = saved.exact(ids) {
                layout = exact
                blockedWindows.formUnion(saved.untiledMembers(ids, in: area, gap: gap))
            }
            layoutMembers[display.id] = ids
        }
        for id in layout.ids where !ids.contains(id) { layout.remove(id) }
        if !layout.canFit(in: area, gap: gap) { layout = Layout() }
        let existingIDs = Set(layout.ids)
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
            } else if !blockedWindows.contains(window.id) {
                if !layout.insert(window.id, in: area, gap: gap, direction: direction,
                                  minimumSize: minimumSize(for: window.id)),
                   let packed = packedLayout(layout.ids + [window.id], in: area) {
                    layout = packed
                }
            }
        }

        var observed = Dictionary(uniqueKeysWithValues: candidates.map { ($0.id, $0.frame) })
        let arrivalOrder = candidates.filter { !existingIDs.contains($0.id) } +
            candidates.filter { existingIDs.contains($0.id) }
        let gridIDs = Set(candidates.filter(\.centersInTile).map(\.id))
        let placementOrder = arrivalOrder.filter(\.centersInTile) + arrivalOrder.filter { !$0.centersInTile }
        for _ in 0..<(candidates.count * 3) {
            let frames = layout.frames(in: area, gap: gap)
            var failed = false
            for window in placementOrder {
                guard let frame = frames[window.id] else { continue }
                let snapshot = originals[window.id]
                let current = observed[window.id]
                if let snapshot, let current, snapshot.target == frame, snapshot.lastPlaced.isNear(current) { continue }
                let original = snapshot?.window ?? window
                var constraint: CGSize?
                if let placed = window.place(in: frame, from: current, fittingTile: true, tileArea: area,
                                             constrainedTo: { constraint = $0 }) {
                    observed[window.id] = placed
                    originals[window.id] = Original(window: original, target: frame, lastPlaced: placed)
                    if window.centersInTile, layout.fitGrid(window.id, size: placed.size, in: area,
                                                          gap: gap, preservingSizesOf: gridIDs) {
                        failed = true
                        break
                    }
                } else {
                    observed[window.id] = AccessibilityWindows.frame(of: window.element)
                    if let constraint {
                        let old = minimumSize(for: window.id)
                        let minimum = CGSize(width: max(old.width, constraint.width), height: max(old.height, constraint.height))
                        if minimum != old {
                            minimumSizes[window.id] = minimum
                            layout.setMinimumSize(minimum, for: window.id)
                            if layout.canFit(in: area, gap: gap) {
                                failed = true
                                break
                            }
                            if let packed = packedLayout(layout.ids, in: area) {
                                layout = packed
                                failed = true
                                break
                            }
                        }
                    }
                    let rejected = arrivalOrder.last {
                        !existingIDs.contains($0.id) && frames[$0.id] != nil
                    } ?? window
                    let rejectedOriginal = originals.removeValue(forKey: rejected.id)?.window ?? rejected
                    observed[rejected.id] = rejected.place(in: rejectedOriginal.frame)
                    blockedWindows.insert(rejected.id)
                    layout.remove(rejected.id)
                    failed = true
                    break
                }
            }
            if !failed { break }
        }
        layouts[display.id] = layout.ids.isEmpty ? nil : layout
        savedLayouts[display.id, default: SpaceLayouts()].remember(layout, members: ids, in: area, gap: gap)
    }

    private func minimumSize(for id: CGWindowID) -> CGSize {
        minimumSizes[id] ?? CGSize(width: 120, height: 80)
    }

    private func packedLayout(_ ids: [CGWindowID], in area: CGRect) -> Layout? {
        guard direction == .automatic else { return nil }
        return Layout.packing(ids, minimumSizes: minimumSizes, in: area, gap: gap)
    }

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
        spotlightReopen.stop()
        if restore && AXIsProcessTrusted() {
            for item in Array(originals.values) { restoreWindow(item.window) }
        }
        originals.removeAll()
        layouts.removeAll()
        savedLayouts.removeAll()
        layoutMembers.removeAll()
        previous.removeAll()
        blockedWindows.removeAll()
        minimumSizes.removeAll()
        pendingDeparture = nil
        spaceArrivalDeadline = 0
        mouseWasDown = false
        lastSnapshot = nil
        nextAXScan = 0
        axCatchupUntil = 0
    }

    private func axRect(_ rect: CGRect, top: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
    }

    private func coverage(_ rect: CGRect, in bounds: CGRect) -> CGFloat {
        let intersection = rect.intersection(bounds)
        return intersection.isNull ? 0 : intersection.width * intersection.height
    }
}
