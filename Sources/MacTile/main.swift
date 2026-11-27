import AppKit

let application = NSApplication.shared
let delegate = StatusMenu()
application.setActivationPolicy(.accessory)
application.delegate = delegate
application.run()
