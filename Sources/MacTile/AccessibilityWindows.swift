// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ApplicationServices

struct AccessibleWindow {
    let id: CGWindowID
    let element: AXUIElement
    let frame: CGRect
    let centersInTile: Bool

    func place(in target: CGRect, from observed: CGRect? = nil, fittingTile: Bool = false, tileArea: CGRect? = nil,
               constrainedTo: (CGSize) -> Void = { _ in }) -> CGRect? {
        guard let current = observed ?? AccessibilityWindows.frame(of: element) else { return nil }
        return Self.place(in: target, from: current, fittingTile: fittingTile, centersInTile: centersInTile, tileArea: tileArea,
                          readFrame: { AccessibilityWindows.frame(of: element) },
                          setPosition: setPosition, setSize: setSize, constrainedTo: constrainedTo)
    }

    static func place(in target: CGRect, from current: CGRect, fittingTile: Bool, centersInTile: Bool = false,
                      tileArea: CGRect? = nil,
                      readFrame: () -> CGRect?,
                      setPosition: (CGPoint) -> Void, setSize: (CGSize) -> Void,
                      constrainedTo: (CGSize) -> Void = { _ in }) -> CGRect? {
        func exactEnough(_ frame: CGRect) -> Bool {
            frame.isNear(target) && (!fittingTile || target.contains(frame))
        }
        if exactEnough(current) { return current }

        func frame(at origin: CGPoint) -> CGRect? {
            guard let current = readFrame() else { return nil }
            if current.origin.isNear(origin) { return current }
            setPosition(origin)
            return readFrame()
        }

        let resize = !current.size.isNear(target.size)
            || (fittingTile && (current.width > target.width || current.height > target.height))
        let shrinks = target.width <= current.width && target.height <= current.height
        if resize && shrinks { setSize(target.size) }
        if !current.origin.isNear(target.origin) || (fittingTile && current.origin != target.origin) {
            setPosition(target.origin)
        }
        if resize && !shrinks { setSize(target.size) }
        guard var placed = frame(at: target.origin) else { return nil }
        if exactEnough(placed) { return placed }

        let snapTolerance: CGFloat = 24
        guard fittingTile else { return nil }
        guard placed.size.isNear(target.size, tolerance: snapTolerance) else {
            if resize && (placed.width > target.width + snapTolerance || placed.height > target.height + snapTolerance) {
                constrainedTo(CGSize(width: placed.width > target.width + snapTolerance ? placed.width : 0,
                                     height: placed.height > target.height + snapTolerance ? placed.height : 0))
            }
            return nil
        }
        guard placed.origin.isNear(target.origin) else { return nil }
        var smaller = target.size
        let retrySteps: [CGFloat] = [3, 5, 8, 8]
        for step in retrySteps {
            guard placed.width > target.width || placed.height > target.height else { break }
            if placed.width > target.width { smaller.width -= step }
            if placed.height > target.height { smaller.height -= step }
            setSize(smaller)
            guard let adjusted = frame(at: target.origin) else { return nil }
            placed = adjusted
        }
        if placed.width > target.width || placed.height > target.height {
            constrainedTo(CGSize(width: placed.width > target.width ? placed.width : 0,
                                 height: placed.height > target.height ? placed.height : 0))
            return nil
        }
        guard target.contains(placed), placed.size.isNear(target.size, tolerance: snapTolerance) else { return nil }
        if centersInTile {
            let x = gridOffset(slack: target.width - placed.width, atStart: target.minX == tileArea?.minX,
                               atEnd: target.maxX == tileArea?.maxX)
            let y = gridOffset(slack: target.height - placed.height, atStart: target.minY == tileArea?.minY,
                               atEnd: target.maxY == tileArea?.maxY)
            let origin = CGPoint(x: target.minX + x, y: target.minY + y)
            if !placed.origin.isNear(origin, tolerance: 0.5) {
                setPosition(origin)
                guard let aligned = readFrame(), target.contains(aligned), aligned.origin.isNear(origin) else { return nil }
                placed = aligned
            }
        }
        return placed
    }

    private static func gridOffset(slack: CGFloat, atStart: Bool, atEnd: Bool) -> CGFloat {
        if atStart != atEnd { return atStart ? slack : 0 }
        return (slack / 2).rounded(.down)
    }

    private func setPosition(_ origin: CGPoint) {
        var point = origin
        if let value = AXValueCreate(.cgPoint, &point) {
            AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value)
        }
    }

    private func setSize(_ target: CGSize) {
        var size = target
        if let value = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value)
        }
    }
}

@MainActor
enum AccessibilityWindows {
    nonisolated private static let frameAttributes = [kAXPositionAttribute, kAXSizeAttribute]
    private static let windowAttributes = frameAttributes + [
        kAXSubroleAttribute, kAXMinimizedAttribute, "AXFullScreen"
    ]

    struct VisibleWindow: Equatable {
        let id: CGWindowID
        let pid: pid_t
        let frame: CGRect

        init?(_ info: [String: Any]) {
            guard info[kCGWindowLayer as String] as? Int == 0,
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = info[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  frame.width > 1, frame.height > 1 else { return nil }
            self.id = id
            self.pid = pid
            self.frame = frame
        }
    }

    static func snapshot() -> [VisibleWindow]? {
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        return info.compactMap(VisibleWindow.init).sorted { $0.id < $1.id }
    }

    static func visible(in snapshot: [VisibleWindow], previous: [CGWindowID: AccessibleWindow]) -> [AccessibleWindow] {
        let groups = Dictionary(grouping: snapshot, by: \.pid)
        var result: [AccessibleWindow] = []
        for app in NSWorkspace.shared.runningApplications
            where app.activationPolicy == .regular && app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            guard var visible = groups[app.processIdentifier], !app.isHidden else { continue }
            let centersInTile = app.bundleIdentifier == "com.apple.Terminal"
            let application = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(application, 0.10)
            guard let windows = read(kAXWindowsAttribute, from: application) as? [AXUIElement] else { continue }
            for window in windows {
                var values: CFArray?
                guard AXUIElementCopyMultipleAttributeValues(window, windowAttributes as CFArray, [], &values) == .success,
                      let attributes = values as? [CFTypeRef], attributes.count == windowAttributes.count,
                      attributes[2] as? String == kAXStandardWindowSubrole,
                      attributes[3] as? Bool != true, attributes[4] as? Bool != true,
                      let frame = frame(position: attributes[0], size: attributes[1]) else { continue }
                let existing = visible.firstIndex {
                    guard $0.frame.isNear(frame, tolerance: 4), let old = previous[$0.id] else { return false }
                    return CFEqual(old.element, window)
                }
                guard let index = existing ?? visible.firstIndex(where: {
                    previous[$0.id] == nil && $0.frame.isNear(frame, tolerance: 4)
                }) else { continue }
                let item = visible.remove(at: index)
                if existing == nil && !(settable(kAXPositionAttribute, on: window) && settable(kAXSizeAttribute, on: window)) {
                    continue
                }
                result.append(AccessibleWindow(id: item.id, element: window, frame: frame, centersInTile: centersInTile))
            }
        }
        return result.sorted { $0.id < $1.id }
    }

    static func focusedWindow(pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.10)
        guard let value = read(kAXFocusedWindowAttribute, from: app),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    static func openNewWindow(in application: NSRunningApplication) -> Bool {
        guard let command = menuItems(in: application).first(where: isPlainCommandN) else { return false }
        return AXUIElementPerformAction(command, kAXPressAction as CFString) == .success
    }

    static func openExplicitNewWindow(in application: NSRunningApplication) -> Bool {
        let commands = menuItems(in: application).compactMap { item -> AXUIElement? in
            guard let title = read(kAXTitleAttribute, from: item) as? String,
                  isNewWindowTitle(title), read(kAXEnabledAttribute, from: item) as? Bool == true else { return nil }
            let submenu = children(of: item) ?? []
            if submenu.isEmpty { return item }
            let defaults = submenu.flatMap { children(of: $0) ?? [] }.filter(isPlainCommandN)
            return defaults.count == 1 ? defaults.first : nil
        }
        guard commands.count == 1, let command = commands.first else { return false }
        return AXUIElementPerformAction(command, kAXPressAction as CFString) == .success
    }

    private static let newWindowTitles: Set<String> = [
        "new window", "new finder window",
        "nieuw venster", "nieuw finder-venster",
        "neues fenster", "neues finder-fenster",
        "nouvelle fenêtre", "nouvelle fenêtre du finder",
        "nueva ventana", "nueva ventana del finder",
        "nuova finestra", "nuova finestra del finder",
        "nova janela", "nova janela do finder"
    ]

    private static func isNewWindowTitle(_ title: String) -> Bool {
        newWindowTitles.contains(title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    private static func isPlainCommandN(_ item: AXUIElement) -> Bool {
        (read(kAXMenuItemCmdCharAttribute, from: item) as? String)?.lowercased() == "n"
            && read(kAXMenuItemCmdModifiersAttribute, from: item) as? Int == 0
            && read(kAXEnabledAttribute, from: item) as? Bool == true
    }

    private static func menuItems(in application: NSRunningApplication) -> [AXUIElement] {
        guard !application.isTerminated else { return [] }
        let app = AXUIElementCreateApplication(application.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.10)
        guard let bar = read(kAXMenuBarAttribute, from: app), CFGetTypeID(bar) == AXUIElementGetTypeID(),
              let headings = children(of: bar as! AXUIElement) else { return [] }
        return headings.flatMap { children(of: $0) ?? [] }.flatMap { children(of: $0) ?? [] }
    }

    private static func children(of element: AXUIElement) -> [AXUIElement]? {
        read(kAXChildrenAttribute, from: element) as? [AXUIElement]
    }

    nonisolated static func frame(of element: AXUIElement) -> CGRect? {
        var values: CFArray?
        if AXUIElementCopyMultipleAttributeValues(element, frameAttributes as CFArray, [], &values) == .success,
           let attributes = values as? [CFTypeRef], attributes.count == frameAttributes.count,
           let frame = frame(position: attributes[0], size: attributes[1]) {
            return frame
        }
        guard let position = read(kAXPositionAttribute, from: element),
              let size = read(kAXSizeAttribute, from: element) else { return nil }
        return frame(position: position, size: size)
    }

    nonisolated private static func frame(position: CFTypeRef, size: CFTypeRef) -> CGRect? {
        guard CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
              AXValueGetValue(size as! AXValue, .cgSize, &dimensions),
              point.x.isFinite, point.y.isFinite, dimensions.width.isFinite, dimensions.height.isFinite,
              dimensions.width > 0, dimensions.height > 0 else { return nil }
        return CGRect(origin: point, size: dimensions)
    }

    nonisolated private static func read(_ attribute: String, from window: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    private static func settable(_ attribute: String, on window: AXUIElement) -> Bool {
        var settable: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(window, attribute as CFString, &settable) == .success && settable.boolValue
    }
}

extension CGPoint {
    func isNear(_ other: CGPoint, tolerance: CGFloat = 2) -> Bool {
        abs(x - other.x) <= tolerance && abs(y - other.y) <= tolerance
    }
}

extension CGSize {
    func isNear(_ other: CGSize, tolerance: CGFloat = 2) -> Bool {
        abs(width - other.width) <= tolerance && abs(height - other.height) <= tolerance
    }
}

extension CGRect {
    func isNear(_ other: CGRect, tolerance: CGFloat = 2) -> Bool {
        origin.isNear(other.origin, tolerance: tolerance)
            && size.isNear(other.size, tolerance: tolerance)
    }
}
