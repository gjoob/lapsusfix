import AppKit

// LSUIElement agent — no dock icon. c.
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

let delegate = AppDelegate()
app.delegate = delegate

// NSApp.run() — RunLoop.main.run() does not wake NSEvent monitors. c.
app.run()
