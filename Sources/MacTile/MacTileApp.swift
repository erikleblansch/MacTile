import AppKit

@main
struct MacTileApp {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        let delegate = StatusMenu()
        application.setActivationPolicy(.accessory)
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}
