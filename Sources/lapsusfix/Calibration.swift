import AppKit

// 4-pass keyboard calibration. Each pass collects up to 47 symbol keys
// (rows: 13 top, 13 q, 11 a, 10 z). Enter ends a pass, Del undoes one char,
// Esc shows a confirmation dialog and aborts the whole calibration on Yes. c.
final class CalibrationController {

    private static let rowSizes = [13, 13, 11, 10]
    private static let totalKeys = 47

    enum PassKind: Int, CaseIterable {
        case firstUnshifted = 0
        case firstShifted
        case secondUnshifted
        case secondShifted

        var instructions: String {
            switch self {
            case .firstUnshifted:
                return """
                Pass 1 of 4 — first layout, no Shift
                Switch your keyboard to the first layout (Latin/English). Type all symbol \
                keys in order, row by row (top → Q-row → A-row → Z-row), then press Enter.
                Enter — finish pass.   Del — remove last symbol.   Esc — abort calibration.
                """
            case .firstShifted:
                return """
                Pass 2 of 4 — first layout, with Shift
                Repeat the same sequence while HOLDING SHIFT (CapsLock won't work). Press Enter when done.
                Enter — finish pass.   Del — remove last symbol.   Esc — abort calibration.
                """
            case .secondUnshifted:
                return """
                Pass 3 of 4 — second layout, no Shift
                Switch your keyboard to the second layout (Cyrillic/Russian). Type the same keys in the same order, then press Enter.
                Enter — finish pass.   Del — remove last symbol.   Esc — abort calibration.
                """
            case .secondShifted:
                return """
                Pass 4 of 4 — second layout, with Shift
                Same sequence as before, holding Shift. Press Enter to save and finish calibration.
                Enter — finish pass.   Del — remove last symbol.   Esc — abort calibration.
                """
            }
        }
    }

    private var passes: [PassKind: [Character]] = [:]
    private var currentPassIdx = 0
    private var currentChars: [Character] = []

    private var window: NSWindow?
    private var instructionLabel: NSTextField?
    private var keyboardView: KeyboardView?
    private var statusLabel: NSTextField?
    private var monitor: Any?

    private let onComplete: (LayoutMap?) -> Void

    init(onComplete: @escaping (LayoutMap?) -> Void) {
        self.onComplete = onComplete
    }

    func start() {
        buildWindow()
        installMonitor()
        refreshUI()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func buildWindow() {
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 420),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        w.title = "Calibrate layout"
        w.isReleasedWhenClosed = false
        w.center()

        let content = NSView(frame: NSRect(x: 0, y: 0, width: 620, height: 420))

        let instr = NSTextField(wrappingLabelWithString: "")
        instr.frame = NSRect(x: 20, y: 250, width: 580, height: 150)
        instr.font = NSFont.systemFont(ofSize: 12)
        instr.alignment = .left
        content.addSubview(instr)
        self.instructionLabel = instr

        let kb = KeyboardView(frame: NSRect(x: 20, y: 60, width: 580, height: 180))
        content.addSubview(kb)
        self.keyboardView = kb

        let status = NSTextField(labelWithString: "")
        status.frame = NSRect(x: 20, y: 20, width: 580, height: 24)
        status.font = NSFont.systemFont(ofSize: 12)
        status.alignment = .center
        content.addSubview(status)
        self.statusLabel = status

        w.contentView = content
        self.window = w
    }

    private func installMonitor() {
        self.monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self = self else { return event }
            // Only intercept events targeted at our calibration window. c.
            if event.window !== self.window { return event }
            return self.handle(event)
        }
    }

    private func teardown() {
        if let m = self.monitor {
            NSEvent.removeMonitor(m)
            self.monitor = nil
        }
        self.window?.orderOut(nil)
        self.window?.close()
        self.window = nil
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        switch event.keyCode {
        case 53:            // Esc
            handleEsc()
        case 36, 76:        // Return / numpad Enter
            handleEnter()
        case 51, 117:       // Backspace / Forward Delete
            handleDel()
        default:
            handleChar(event)
        }
        return nil
    }

    private func handleChar(_ event: NSEvent) {
        if event.specialKey != nil { return }
        guard let chars = event.characters, let c = chars.first else { return }
        let scalar = c.unicodeScalars.first!
        // Reject control codes (Tab, etc.). c.
        if scalar.value < 0x20 || scalar.value == 0x7F { return }
        if currentChars.count >= Self.totalKeys { return }
        currentChars.append(c)
        refreshUI()
    }

    private func handleDel() {
        if currentChars.isEmpty { return }
        currentChars.removeLast()
        refreshUI()
    }

    // Esc confirms via modal alert, then aborts the whole calibration without saving. c.
    private func handleEsc() {
        let alert = NSAlert()
        alert.messageText = "Abort calibration?"
        alert.informativeText = "Your input so far will not be saved."
        // First-added button is the default — make the safe choice default. c.
        alert.addButton(withTitle: "Continue calibration")
        alert.addButton(withTitle: "Abort")
        let response = alert.runModal()
        if response == .alertSecondButtonReturn {
            Logger.verbose("calibration cancelled")
            teardown()
            onComplete(nil)
        }
    }

    private func handleEnter() {
        if currentChars.isEmpty { return }
        let kind = Self.passOrderItem(currentPassIdx)
        passes[kind] = currentChars
        currentPassIdx += 1
        currentChars = []
        if currentPassIdx >= PassKind.allCases.count {
            finishAndSave()
        } else {
            refreshUI()
        }
    }

    private static func passOrderItem(_ idx: Int) -> PassKind {
        return PassKind(rawValue: idx)!
    }

    private func finishAndSave() {
        let p1 = passes[.firstUnshifted] ?? []
        let p2 = passes[.firstShifted] ?? []
        let p3 = passes[.secondUnshifted] ?? []
        let p4 = passes[.secondShifted] ?? []

        // Per-pass length mismatch between the two layouts means we can't pair chars
        // by position. Abort without saving and let the user redo. c.
        if p1.count != p3.count || p2.count != p4.count {
            Logger.log("calibration length mismatch p1=\(p1.count) p2=\(p2.count) p3=\(p3.count) p4=\(p4.count)")
            teardown()
            onComplete(nil)
            return
        }

        var pairs: [(Character, Character)] = []
        for i in 0..<p1.count { pairs.append((p1[i], p3[i])) }
        for i in 0..<p2.count { pairs.append((p2[i], p4[i])) }

        let map = LayoutMap(pairs: pairs)
        Logger.verbose("calibration done pairs=\(pairs.count)")
        teardown()
        onComplete(map)
    }

    private func refreshUI() {
        let kind = Self.passOrderItem(currentPassIdx)
        instructionLabel?.stringValue = kind.instructions
        keyboardView?.update(chars: currentChars)
        statusLabel?.stringValue = "\(currentChars.count)/\(Self.totalKeys) — Pass \(currentPassIdx + 1) of 4"
    }
}

// Schematic ANSI keyboard: 4 stacked rows of squares (13 / 13 / 11 / 10).
// Each square shows the typed char and highlights when filled. c.
final class KeyboardView: NSView {
    private static let rowSizes = [13, 13, 11, 10]
    private static let keySize: CGFloat = 36
    private static let keyGap: CGFloat = 4
    private static let rowGap: CGFloat = 6

    private var keyLabels: [NSTextField] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        buildKeys()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func buildKeys() {
        let rowHeight = Self.keySize + Self.rowGap
        let totalH = CGFloat(Self.rowSizes.count) * rowHeight - Self.rowGap
        let baseY = (bounds.height - totalH) / 2

        for (rowIdx, count) in Self.rowSizes.enumerated() {
            // Visual offset to suggest staggered ANSI rows. c.
            let xOffset = CGFloat(rowIdx) * (Self.keySize / 2)
            let rowWidth = CGFloat(count) * Self.keySize + CGFloat(count - 1) * Self.keyGap
            let baseX = (bounds.width - rowWidth) / 2 - CGFloat(Self.rowSizes.count - 1) * Self.keySize / 4 + xOffset
            // Top row at the top: highest y. c.
            let y = baseY + CGFloat(Self.rowSizes.count - 1 - rowIdx) * rowHeight

            for i in 0..<count {
                let x = baseX + CGFloat(i) * (Self.keySize + Self.keyGap)
                let lbl = NSTextField()
                lbl.frame = NSRect(x: x, y: y, width: Self.keySize, height: Self.keySize)
                lbl.isEditable = false
                lbl.isSelectable = false
                lbl.isBezeled = true
                lbl.bezelStyle = .squareBezel
                lbl.alignment = .center
                lbl.font = NSFont.systemFont(ofSize: 14)
                lbl.drawsBackground = true
                lbl.backgroundColor = NSColor.controlBackgroundColor
                lbl.textColor = NSColor.labelColor
                lbl.stringValue = ""
                addSubview(lbl)
                keyLabels.append(lbl)
            }
        }
    }

    func update(chars: [Character]) {
        for (i, lbl) in keyLabels.enumerated() {
            if i < chars.count {
                lbl.stringValue = String(chars[i])
                lbl.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.35)
            } else {
                lbl.stringValue = ""
                lbl.backgroundColor = NSColor.controlBackgroundColor
            }
        }
    }
}
