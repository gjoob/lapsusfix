import AppKit

final class HotkeyListener {
    private weak var delegate: AppDelegate?
    private var monitor: Any?
    private let workQueue = DispatchQueue(label: "io.github.gjoob.lapsusfix.work", qos: .userInitiated)
    private var matcherState = HotkeyMatcherState()

    // Cached on a backing field so we don't JSON-decode Preferences on every
    // flagsChanged event. Refreshed by reloadChords() when the user edits. c.
    private var chords: [Chord] = Preferences.chords

    init(delegate: AppDelegate) {
        self.delegate = delegate
    }

    func start() {
        self.monitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handle(event)
        }
        Logger.log("hotkey monitor installed chords=\(chords.count)")
    }

    func reloadChords() {
        chords = Preferences.chords
        Logger.verbose("hotkey chords reloaded count=\(chords.count)")
    }

    deinit {
        if let monitor = self.monitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    private func handle(_ event: NSEvent) {
        guard let chord = matchHotkey(event: event, state: &matcherState, chords: chords) else {
            return
        }
        guard self.delegate?.enabled == true else { return }

        // Snapshot map on the callback thread; AX work runs serially on workQueue so
        // it never blocks .flagsChanged delivery. c.
        let map = self.delegate?.currentMap ?? .default
        let chordName = chord.displayName
        workQueue.async {
            Logger.verbose("fired chord=\(chordName)")
            let outcome = performConversionViaAX(map: map)
            switch outcome {
            case .applied(let sourceAlphabet):
                let targetID = targetInputSourceID(forSourceAlphabet: sourceAlphabet)
                Logger.verbose("ax outcome=applied source=\(sourceAlphabet) target_layout=\(targetID)")
                switchInputSource(to: targetID)
            case .nothingToConvert:
                Logger.verbose("ax outcome=nothingToConvert")
            case .needsClipboardFallback(let reason):
                Logger.verbose("ax outcome=needsClipboardFallback reason=\(reason)")
                let cb = performConversionViaClipboard(map: map)
                switch cb {
                case .applied(let sourceAlphabet):
                    let targetID = targetInputSourceID(forSourceAlphabet: sourceAlphabet)
                    Logger.verbose("clipboard outcome=applied source=\(sourceAlphabet) target_layout=\(targetID)")
                    switchInputSource(to: targetID)
                case .nothingToConvert:
                    Logger.verbose("clipboard outcome=nothingToConvert")
                case .failed(let cbReason):
                    Logger.verbose("clipboard outcome=failed reason=\(cbReason)")
                }
            case .failed(let reason):
                Logger.verbose("ax outcome=failed reason=\(reason)")
            }
        }
    }
}
