// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ApplicationServices

@MainActor
final class SpotlightReopen {
    private enum AppResult {
        case search
        case grid
    }

    private struct Reopen {
        let application: NSRunningApplication
        let windows: [AXUIElement]
    }

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var generation = 0

    func startIfNeeded() {
        guard #available(macOS 27, *), tap == nil, CGPreflightListenEventAccess() else { return }
        let events = (CGEventMask(1) << CGEventType.keyDown.rawValue)
            | (CGEventMask(1) << CGEventType.leftMouseDown.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: events, callback: { _, type, event, context in
                if let context {
                    MainActor.assumeIsolated {
                        Unmanaged<SpotlightReopen>.fromOpaque(context).takeUnretainedValue().observe(type, event: event)
                    }
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ), let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return }
        self.tap = tap
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
        guard let tap else { return }
        generation += 1
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(tap)
        source = nil
        self.tap = nil
    }

    private func observe(_ type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        let modifiers: CGEventFlags = [.maskCommand, .maskControl, .maskShift, .maskAlternate]
        guard event.flags.intersection(modifiers).isEmpty else { return }
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .keyDown && key == 53 {
            generation += 1
            return
        }
        let enter = type == .keyDown && (key == 36 || key == 76)
            && event.getIntegerValueField(.keyboardEventAutorepeat) == 0
        let click = type == .leftMouseDown
        guard enter || click, let panel = spotlightPanel() else { return }
        generation += 1
        let cell = enter ? selectedCell(in: panel) : clickedCell(at: event.location, in: panel)
        guard let cell, let kind = appResult(for: cell),
              enter || kind == .grid || event.getIntegerValueField(.mouseEventClickState) == 2,
              let application = runningApplication(for: cell),
              let windows = standardWindows(in: application), !windows.isEmpty else { return }
        continueReopen(Reopen(application: application, windows: windows), generation: generation,
                       after: .milliseconds(180), retries: 8)
    }

    private func continueReopen(_ request: Reopen, generation: Int, after delay: DispatchTimeInterval, retries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.tap != nil, self.generation == generation, !request.application.isTerminated else { return }
            if self.spotlightPanel() != nil ||
                NSWorkspace.shared.frontmostApplication?.processIdentifier != request.application.processIdentifier {
                if retries > 0 {
                    self.continueReopen(request, generation: generation, after: .milliseconds(90), retries: retries - 1)
                }
                return
            }
            guard let windows = self.standardWindows(in: request.application), windows.count == request.windows.count,
                  windows.allSatisfy({ window in request.windows.contains { CFEqual($0, window) } }) else { return }
            _ = AccessibilityWindows.openExplicitNewWindow(in: request.application)
        }
    }

    private func spotlightPanel() -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        guard let focused = element(read(kAXFocusedApplicationAttribute, from: system)) else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(focused, &pid) == .success,
              NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.campo" else { return nil }
        let host = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(host, 0.06)
        guard let panel = element(read(kAXFocusedWindowAttribute, from: host)),
              read(kAXSubroleAttribute, from: panel) as? String == kAXSystemDialogSubrole else { return nil }
        return panel
    }

    private func selectedCell(in panel: AXUIElement) -> AXUIElement? {
        var remaining = [panel]
        for _ in 0..<32 {
            guard let node = remaining.popLast() else { break }
            if read(kAXSubroleAttribute, from: node) as? String == "AXCollectionList" {
                let selection = read(kAXSelectedChildrenAttribute, from: node) as? [AXUIElement] ?? []
                return selection.count == 1 ? selection.first : nil
            }
            remaining.append(contentsOf: children(of: node).reversed())
        }
        return nil
    }

    private func contains(_ point: CGPoint, in cell: AXUIElement) -> Bool {
        guard let position = read(kAXPositionAttribute, from: cell), CFGetTypeID(position) == AXValueGetTypeID(),
              let size = read(kAXSizeAttribute, from: cell), CFGetTypeID(size) == AXValueGetTypeID() else { return false }
        var origin = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(size as! AXValue, .cgSize, &dimensions) else { return false }
        return CGRect(origin: origin, size: dimensions).contains(point)
    }

    private func clickedCell(at point: CGPoint, in panel: AXUIElement) -> AXUIElement? {
        var pid: pid_t = 0
        guard AXUIElementGetPid(panel, &pid) == .success else { return nil }
        let host = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(host, 0.06)
        var hit: AXUIElement?
        if AXUIElementCopyElementAtPosition(host, Float(point.x), Float(point.y), &hit) == .success {
            for _ in 0..<6 {
                guard let node = hit, !CFEqual(node, panel) else { break }
                if appResult(for: node) != nil { return node }
                hit = element(read(kAXParentAttribute, from: node))
            }
        }
        guard let selected = selectedCell(in: panel), contains(point, in: selected) else { return nil }
        return selected
    }

    private func appResult(for cell: AXUIElement) -> AppResult? {
        guard let identifier = read(kAXIdentifierAttribute, from: cell) as? String else { return nil }
        if identifier.hasPrefix("Identifier:ResultCell,"), identifier.hasSuffix(",Bundle:com.apple.applications") {
            return .search
        }
        if identifier.hasPrefix("Identifier:GridCell,"),
           [",Bundle:com.apple.spotlight.zkw.apps", ",Bundle:com.apple.spotlight.zkw.alphabetic"]
            .contains(where: identifier.hasSuffix) {
            return .grid
        }
        return nil
    }

    private func runningApplication(for cell: AXUIElement) -> NSRunningApplication? {
        guard let title = children(of: cell).first(where: {
                  read(kAXRoleAttribute, from: $0) as? String == kAXStaticTextRole
              }), let name = read(kAXValueAttribute, from: title) as? String, !name.isEmpty else { return nil }
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let matches = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated && $0.processIdentifier != currentPID
                && $0.bundleURL?.pathExtension == "app" && $0.localizedName == name
        }
        return matches.count == 1 ? matches.first : nil
    }

    private func standardWindows(in application: NSRunningApplication) -> [AXUIElement]? {
        let app = AXUIElementCreateApplication(application.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.06)
        return (read(kAXWindowsAttribute, from: app) as? [AXUIElement])?.filter {
            read(kAXSubroleAttribute, from: $0) as? String == kAXStandardWindowSubrole
        }
    }

    private func children(of element: AXUIElement) -> [AXUIElement] {
        read(kAXChildrenAttribute, from: element) as? [AXUIElement] ?? []
    }

    private func read(_ attribute: String, from element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }

    private func element(_ value: CFTypeRef?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let node = value as! AXUIElement
        return node
    }
}
