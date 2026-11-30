// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ApplicationServices

@MainActor
final class WindowNotifications {
    private let onChange: () -> Void
    private var observers: [pid_t: AXObserver] = [:]
    private var unsupported: Set<pid_t> = []

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
    }

    func update(apps: [NSRunningApplication]) {
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let pids = Set(apps.filter { $0.activationPolicy == .regular }.map(\.processIdentifier))
            .subtracting([currentPID])
        for pid in Array(observers.keys) where !pids.contains(pid) { remove(pid) }
        unsupported.formIntersection(pids)
        for pid in pids where observers[pid] == nil && !unsupported.contains(pid) { observe(pid) }
    }

    func stop() {
        for pid in Array(observers.keys) { remove(pid) }
        unsupported.removeAll()
    }

    private func observe(_ pid: pid_t) {
        var created: AXObserver?
        guard AXObserverCreate(pid, { _, _, _, info in
            guard let info else { return }
            MainActor.assumeIsolated {
                Unmanaged<WindowNotifications>.fromOpaque(info).takeUnretainedValue().onChange()
            }
        }, &created) == .success, let observer = created else { return }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.05)
        let info = Unmanaged.passUnretained(self).toOpaque()
        let createdWindow = AXObserverAddNotification(observer, app, kAXWindowCreatedNotification as CFString, info)
        let focusedWindow = AXObserverAddNotification(observer, app, kAXFocusedWindowChangedNotification as CFString, info)
        guard createdWindow == .success || focusedWindow == .success else {
            if createdWindow == .notificationUnsupported && focusedWindow == .notificationUnsupported {
                unsupported.insert(pid)
            }
            return
        }
        observers[pid] = observer
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    private func remove(_ pid: pid_t) {
        guard let observer = observers.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }
}
