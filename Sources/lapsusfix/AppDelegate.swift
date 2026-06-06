import AppKit
import ApplicationServices

final class AppDelegate: NSObject, NSApplicationDelegate {
    // Shared enabled flag — StatusBarController toggles it, HotkeyListener reads it.
    // Backed by Preferences so the toggle survives restarts. c.
    var enabled: Bool {
        get { Preferences.enabled }
        set { Preferences.enabled = newValue }
    }

    // Active layout map — read at launch from disk, falls back to default. Used by
    // the conversion core and hotkey integration. c.
    var currentMap: LayoutMap = .default

    private let layoutStorage = LayoutStorage()

    private var statusBar: StatusBarController?
    private var hotkey: HotkeyListener?
    private var calibration: CalibrationController?
    private var hotkeysWindow: HotkeysWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let pid = ProcessInfo.processInfo.processIdentifier
        let ppid = getppid()
        let trusted = AXIsProcessTrusted()

        // Apply verbose flag and rotate before the first log line. c.
        Logger.isVerbose = Preferences.verboseLogging
        Logger.rotateIfNeeded()

        Logger.log("started PID=\(pid) PPID=\(ppid) trusted=\(trusted) build=\(kBuildTimestamp)")

        self.statusBar = StatusBarController(delegate: self)

        // Rewrite stale plist if .app moved since last launch. c.
        LoginItem.refreshPathIfStale()

        AccessibilityCheck.ensureAccessibility()

        loadLayout()

        self.hotkey = HotkeyListener(delegate: self)
        self.hotkey?.start()
    }

    func loadLayout() {
        if let loaded = layoutStorage.load() {
            self.currentMap = loaded
            Logger.log("layout source=file path=\(layoutStorage.fileURL.path)")
        } else {
            self.currentMap = .default
            Logger.log("layout source=default")
        }
    }

    func startCalibration() {
        if calibration != nil { return }  // already running
        Logger.verbose("calibration started")
        let controller = CalibrationController { [weak self] map in
            self?.handleCalibrationResult(map)
        }
        self.calibration = controller
        controller.start()
    }

    func showHotkeysWindow() {
        if hotkeysWindow == nil {
            hotkeysWindow = HotkeysWindowController(appDelegate: self)
        }
        hotkeysWindow?.show()
    }

    // Called by HotkeysWindowController after the chord list mutates. c.
    func hotkeyChordsChanged() {
        hotkey?.reloadChords()
    }

    private func handleCalibrationResult(_ map: LayoutMap?) {
        self.calibration = nil
        guard let map = map else {
            Logger.verbose("calibration aborted, no save")
            return
        }
        do {
            try layoutStorage.save(map)
            Logger.verbose("layout calibrated path=\(layoutStorage.fileURL.path)")
            loadLayout()
        } catch {
            Logger.log("layout save failed error=\(error)")
        }
    }
}
