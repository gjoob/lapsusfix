import AppKit

final class HotkeysWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private weak var appDelegate: AppDelegate?
    private var chords: [Chord]
    private let tableView = NSTableView()
    private let removeButton = NSButton(title: "−", target: nil, action: nil)
    private var recorder: HotkeyRecorder?

    init(appDelegate: AppDelegate) {
        self.appDelegate = appDelegate
        self.chords = Preferences.chords

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 280),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Hotkeys"
        window.isReleasedWhenClosed = false

        super.init(window: window)
        setupUI()
        updateRemoveButtonState()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    func show() {
        chords = Preferences.chords
        tableView.reloadData()
        updateRemoveButtonState()
        NSApp.activate(ignoringOtherApps: true)
        self.window?.center()
        self.window?.makeKeyAndOrderFront(nil)
    }

    private func setupUI() {
        guard let window = self.window else { return }
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 380, height: 280))

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("chord"))
        column.title = "Hotkey"
        column.width = 320
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.dataSource = self
        tableView.delegate = self
        tableView.allowsMultipleSelection = false
        tableView.rowHeight = 22

        let scroll = NSScrollView(frame: NSRect(x: 20, y: 60, width: 340, height: 200))
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        content.addSubview(scroll)

        let addButton = NSButton(title: "+", target: self, action: #selector(addClicked))
        addButton.bezelStyle = .rounded
        addButton.frame = NSRect(x: 20, y: 20, width: 36, height: 28)
        content.addSubview(addButton)

        removeButton.target = self
        removeButton.action = #selector(removeClicked)
        removeButton.bezelStyle = .rounded
        removeButton.frame = NSRect(x: 60, y: 20, width: 36, height: 28)
        content.addSubview(removeButton)

        window.contentView = content
    }

    // Disallow removing the last chord — otherwise the app has no trigger. c.
    private func updateRemoveButtonState() {
        removeButton.isEnabled = chords.count > 1 && tableView.selectedRow >= 0
    }

    @objc private func addClicked() {
        guard let window = self.window else { return }
        let rec = HotkeyRecorder(window: window) { [weak self] chord in
            guard let self = self else { return }
            self.recorder = nil
            guard let chord = chord else { return }
            let duplicate = self.chords.contains {
                $0.trigger == chord.trigger && $0.heldModifiers == chord.heldModifiers
            }
            if duplicate { return }
            self.chords.append(chord)
            Preferences.chords = self.chords
            self.appDelegate?.hotkeyChordsChanged()
            self.tableView.reloadData()
            self.updateRemoveButtonState()
        }
        self.recorder = rec
        rec.run()
    }

    @objc private func removeClicked() {
        let row = tableView.selectedRow
        guard row >= 0, row < chords.count, chords.count > 1 else { return }
        chords.remove(at: row)
        Preferences.chords = chords
        appDelegate?.hotkeyChordsChanged()
        tableView.reloadData()
        updateRemoveButtonState()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { chords.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("ChordCell")
        let cell: NSTextField
        if let reused = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField {
            cell = reused
        } else {
            cell = NSTextField(labelWithString: "")
            cell.identifier = identifier
            cell.isBordered = false
            cell.drawsBackground = false
            cell.isEditable = false
            cell.font = NSFont.systemFont(ofSize: 13)
        }
        cell.stringValue = chords[row].displayName
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateRemoveButtonState()
    }
}
