import AppKit
import ApplicationServices

final class StatusBarController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let enabledItem: NSMenuItem
    private let launchAtLoginItem: NSMenuItem
    private let verboseLoggingItem: NSMenuItem
    private let englishSubmenu: NSMenu
    private let russianSubmenu: NSMenu
    private weak var delegate: AppDelegate?
    private var trustTimer: Timer?
    private var lastTrusted: Bool?

    init(delegate: AppDelegate) {
        self.delegate = delegate
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.enabledItem = NSMenuItem(
            title: "Enabled",
            action: #selector(toggleEnabled(_:)),
            keyEquivalent: ""
        )
        self.launchAtLoginItem = NSMenuItem(
            title: "Launch at login",
            action: #selector(toggleLaunchAtLogin(_:)),
            keyEquivalent: ""
        )
        self.verboseLoggingItem = NSMenuItem(
            title: "Verbose logging",
            action: #selector(toggleVerboseLogging(_:)),
            keyEquivalent: ""
        )
        self.englishSubmenu = NSMenu()
        self.russianSubmenu = NSMenu()

        super.init()

        self.statusItem.button?.title = "L"

        let menu = NSMenu()
        menu.delegate = self

        let aboutItem = NSMenuItem(
            title: "About LapsusFix",
            action: #selector(showAbout(_:)),
            keyEquivalent: ""
        )
        aboutItem.target = self
        menu.addItem(aboutItem)

        menu.addItem(NSMenuItem.separator())

        self.enabledItem.target = self
        self.enabledItem.state = delegate.enabled ? .on : .off
        menu.addItem(self.enabledItem)

        self.launchAtLoginItem.target = self
        self.launchAtLoginItem.state = LoginItem.isEnabled ? .on : .off
        menu.addItem(self.launchAtLoginItem)

        menu.addItem(NSMenuItem.separator())

        let englishItem = NSMenuItem(title: "English layout", action: nil, keyEquivalent: "")
        englishItem.submenu = self.englishSubmenu
        menu.addItem(englishItem)

        let russianItem = NSMenuItem(title: "Russian layout", action: nil, keyEquivalent: "")
        russianItem.submenu = self.russianSubmenu
        menu.addItem(russianItem)

        menu.addItem(NSMenuItem.separator())

        let hotkeysItem = NSMenuItem(
            title: "Hotkeys…",
            action: #selector(openHotkeys(_:)),
            keyEquivalent: ""
        )
        hotkeysItem.target = self
        menu.addItem(hotkeysItem)

        let calibrateItem = NSMenuItem(
            title: "Calibrate layout…",
            action: #selector(calibrate(_:)),
            keyEquivalent: ""
        )
        calibrateItem.target = self
        menu.addItem(calibrateItem)

        menu.addItem(NSMenuItem.separator())

        self.verboseLoggingItem.target = self
        self.verboseLoggingItem.state = Preferences.verboseLogging ? .on : .off
        menu.addItem(self.verboseLoggingItem)

        let revealLogItem = NSMenuItem(
            title: "Reveal log in Finder",
            action: #selector(revealLog(_:)),
            keyEquivalent: ""
        )
        revealLogItem.target = self
        menu.addItem(revealLogItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(
            title: "Quit LapsusFix",
            action: #selector(quit(_:)),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        self.statusItem.menu = menu

        rebuildInputSourceSubmenus()
        refreshTrustIndicator()
        // The Sequoia ad-hoc quirk can invalidate the Accessibility grant
        // silently while we run; poll cheaply so the icon reflects reality
        // without waiting for the user to open the menu. c.
        trustTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.refreshTrustIndicator()
        }
    }

    // Re-sync state each open: enabled/launchAtLogin may have changed
    // out-of-band (defaults edit, plist removed by user), the trust grant may
    // have dropped (Sequoia quirk), and keyboard layouts may have been
    // added/removed in System Settings since launch. c.
    func menuWillOpen(_ menu: NSMenu) {
        enabledItem.state = (delegate?.enabled == true) ? .on : .off
        launchAtLoginItem.state = LoginItem.isEnabled ? .on : .off
        verboseLoggingItem.state = Preferences.verboseLogging ? .on : .off
        refreshTrustIndicator()
        rebuildInputSourceSubmenus()
    }

    // Status-bar trust indicator: "L" while Accessibility is granted, "L!" when
    // it's not (hotkeys are dead then). Transitions are logged; steady state is
    // not, so the 30 s poll stays quiet. c.
    private func refreshTrustIndicator() {
        let trusted = AXIsProcessTrusted()
        if trusted == lastTrusted { return }
        statusItem.button?.title = trusted ? "L" : "L!"
        statusItem.button?.toolTip = trusted
            ? "LapsusFix"
            : "LapsusFix — no Accessibility permission, hotkeys inactive"
        if !(lastTrusted == nil && trusted) {
            Logger.log("accessibility trust indicator: trusted=\(trusted)")
        }
        lastTrusted = trusted
    }

    // Rebuilt on init and after every selection so checkmarks track Preferences. c.
    private func rebuildInputSourceSubmenus() {
        populate(submenu: englishSubmenu,
                 layouts: keyboardLayouts(matching: .latin),
                 currentID: Preferences.enInputSourceID,
                 action: #selector(selectEnglishSource(_:)))
        populate(submenu: russianSubmenu,
                 layouts: keyboardLayouts(matching: .cyrillic),
                 currentID: Preferences.ruInputSourceID,
                 action: #selector(selectRussianSource(_:)))
    }

    private func populate(submenu: NSMenu, layouts: [InputSourceInfo], currentID: String, action: Selector) {
        submenu.removeAllItems()
        let sorted = layouts.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        for info in sorted {
            let item = NSMenuItem(title: info.name, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = info.id
            item.state = (info.id == currentID) ? .on : .off
            submenu.addItem(item)
        }
    }

    @objc private func toggleEnabled(_ sender: NSMenuItem) {
        guard let delegate = delegate else { return }
        delegate.enabled.toggle()
        sender.state = delegate.enabled ? .on : .off
        Logger.verbose("enabled=\(delegate.enabled)")
    }

    @objc private func toggleLaunchAtLogin(_ sender: NSMenuItem) {
        do {
            if LoginItem.isEnabled {
                try LoginItem.disable()
            } else {
                try LoginItem.enable()
            }
            sender.state = LoginItem.isEnabled ? .on : .off
        } catch {
            Logger.log("LoginItem toggle failed: \(error)")
            let alert = NSAlert()
            alert.messageText = "Couldn't change login-item setting."
            alert.informativeText = "\(error)"
            alert.runModal()
        }
    }

    @objc private func selectEnglishSource(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        let previous = Preferences.enInputSourceID
        guard id != previous else { return }
        Preferences.enInputSourceID = id
        Logger.verbose("enInputSourceID changed from=\(previous) to=\(id)")
        rebuildInputSourceSubmenus()
        promptCalibration(reason: "English keyboard layout changed.")
    }

    @objc private func selectRussianSource(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        let previous = Preferences.ruInputSourceID
        guard id != previous else { return }
        Preferences.ruInputSourceID = id
        Logger.verbose("ruInputSourceID changed from=\(previous) to=\(id)")
        rebuildInputSourceSubmenus()
        promptCalibration(reason: "Russian keyboard layout changed.")
    }

    // The on-disk conversion map is valid only for one specific layout pair, so
    // any source change invalidates calibration. Block until the user decides. c.
    private func promptCalibration(reason: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = reason
        alert.informativeText = "The conversion table was calibrated for the previous layout. Recalibrate now to keep conversions accurate."
        alert.addButton(withTitle: "Calibrate")
        alert.addButton(withTitle: "Later")
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            delegate?.startCalibration()
        }
    }

    @objc private func openHotkeys(_ sender: Any?) {
        delegate?.showHotkeysWindow()
    }

    @objc private func calibrate(_ sender: Any?) {
        delegate?.startCalibration()
    }

    // Toggle verbose logging: persist, apply to the live Logger gate, sync the
    // checkmark, and record the change itself as an always-on line. c.
    @objc private func toggleVerboseLogging(_ sender: NSMenuItem) {
        let newValue = !Preferences.verboseLogging
        Preferences.verboseLogging = newValue
        Logger.isVerbose = newValue
        sender.state = newValue ? .on : .off
        Logger.log("verbose logging \(newValue ? "enabled" : "disabled")")
    }

    @objc private func revealLog(_ sender: Any?) {
        NSWorkspace.shared.activateFileViewerSelecting([Logger.fileURL])
    }

    // Native About panel: app icon, name, version, and Info.plist copyright come
    // for free; we add GitHub + email as clickable credits. Activate first — an
    // LSUIElement agent isn't the active app, so the panel would open behind. c.
    @objc private func showAbout(_ sender: Any?) {
        NSApp.activate(ignoringOtherApps: true)
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        let base: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11),
            .paragraphStyle: para,
        ]
        let credits = NSMutableAttributedString()
        credits.append(NSAttributedString(
            string: "github.com/gjoob/lapsusfix\n",
            attributes: base.merging([.link: URL(string: "https://github.com/gjoob/lapsusfix")!]) { $1 }
        ))
        credits.append(NSAttributedString(
            string: "mastfeller@gmail.com",
            attributes: base.merging([.link: URL(string: "mailto:mastfeller@gmail.com")!]) { $1 }
        ))
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    @objc private func quit(_ sender: Any?) {
        Logger.log("quit requested")
        NSApp.terminate(nil)
    }
}
