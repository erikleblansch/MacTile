import AppKit

@MainActor
final class AppSearch: NSObject, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private struct Result: Sendable {
        let url: URL
        let name: String
    }

    private enum IconState {
        case loading
        case ready(NSImage)
    }

    private let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 500, height: 340),
                                styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel],
                                backing: .buffered, defer: false)
    private let search = NSSearchField()
    private let table = NSTableView()
    private let message = NSTextField(labelWithString: "No applications found")
    private let scroll = NSScrollView()
    private var catalog: [Result] = []
    private var matches: [Result] = []
    private var catalogLoading = false
    private var newInstance = false
    private var icons: [URL: IconState] = [:]
    private let iconQueue = DispatchQueue(label: "io.github.erikleblansch.MacTile.icons", qos: .utility)

    override init() {
        super.init()
        panel.title = "MacTile Search"
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = false
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        search.placeholderString = "Search applications"
        search.setAccessibilityLabel("Search applications")
        search.delegate = self
        search.sendsSearchStringImmediately = true
        table.headerView = nil
        table.rowHeight = 32
        table.style = .inset
        table.autoresizingMask = [.width]
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openSelection)
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("application"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        message.textColor = .secondaryLabelColor
        guard let content = panel.contentView else { return }
        for view in [search, scroll, message] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            search.topAnchor.constraint(equalTo: content.topAnchor, constant: 14),
            search.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            search.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            scroll.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: search.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: search.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12),
            message.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            message.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
        ])
    }

    func toggle(newInstance: Bool) {
        if panel.isKeyWindow {
            panel.orderOut(nil)
            return
        }
        self.newInstance = newInstance
        refreshCatalog()
        search.stringValue = ""
        updateMatches()
        let pointer = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main {
            let safe = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: safe.midX - panel.frame.width / 2,
                                         y: max(safe.minY, safe.maxY - panel.frame.height - 64)))
        }
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(search)
    }

    func controlTextDidChange(_ notification: Notification) { updateMatches() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch NSStringFromSelector(command) {
        case "moveDown:": select(table.selectedRow + 1)
        case "moveUp:": select(table.selectedRow - 1)
        case "insertNewline:": openSelection()
        case "cancelOperation:": panel.orderOut(nil)
        default: return false
        }
        return true
    }

    func numberOfRows(in tableView: NSTableView) -> Int { matches.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let result = matches[row]
        let icon = NSImageView()
        if case let .ready(image) = icons[result.url] {
            icon.image = image
        } else {
            loadIcon(for: result.url)
        }
        let label = NSTextField(labelWithString: result.name)
        label.lineBreakMode = .byTruncatingTail
        let stack = NSStackView(views: [icon, label])
        stack.spacing = 9
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 22),
            icon.heightAnchor.constraint(equalToConstant: 22),
        ])
        return stack
    }

    private func loadIcon(for url: URL) {
        guard icons[url] == nil else { return }
        icons[url] = .loading
        iconQueue.async { [weak self] in
            let image = NSWorkspace.shared.icon(forFile: url.path)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.icons[url] = .ready(image)
                if let row = self.matches.firstIndex(where: { $0.url == url }) {
                    self.table.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: 0))
                }
            }
        }
    }

    @objc private func openSelection() {
        guard matches.indices.contains(table.selectedRow) else { return }
        let result = matches[table.selectedRow]
        panel.orderOut(nil)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = newInstance
        NSWorkspace.shared.openApplication(at: result.url, configuration: configuration) { _, error in
            guard let error else { return }
            DispatchQueue.main.async {
                let alert = NSAlert(error: error)
                alert.runModal()
            }
        }
    }

    private func select(_ row: Int) {
        guard !matches.isEmpty else { return }
        let index = min(max(0, row), matches.count - 1)
        table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        table.scrollRowToVisible(index)
    }

    private func updateMatches() {
        let query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        matches = query.isEmpty ? catalog : catalog.filter { $0.name.localizedStandardContains(query) }
        table.reloadData()
        message.stringValue = catalogLoading ? "Loading applications…" : "No applications found"
        message.isHidden = !matches.isEmpty
        select(0)
    }

    private func refreshCatalog() {
        guard !catalogLoading else { return }
        catalogLoading = true
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.bundleURL)
        Task {
            catalog = await Task.detached(priority: .userInitiated) { Self.applications(including: running) }.value
            catalogLoading = false
            updateMatches()
        }
    }

    nonisolated private static func applications(including running: [URL]) -> [Result] {
        let manager = FileManager.default
        let folders = [URL(fileURLWithPath: "/Applications"), URL(fileURLWithPath: "/System/Applications"),
                       manager.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)]
        var urls = Set(running)
        for folder in folders {
            guard let entries = manager.enumerator(at: folder, includingPropertiesForKeys: nil,
                                                    options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in entries where url.pathExtension.lowercased() == "app" {
                urls.insert(url)
            }
        }
        let own = Bundle.main.bundleURL.standardizedFileURL.path
        return Set(urls.map { $0.standardizedFileURL.path }).filter { $0 != own }.map { path in
            let url = URL(fileURLWithPath: path)
            let properties = try? url.resourceValues(forKeys: [.localizedNameKey])
            let name = properties?.localizedName ?? url.lastPathComponent
            let displayName = name.hasSuffix(".app") ? String(name.dropLast(4)) : name
            return Result(url: url, name: displayName)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
