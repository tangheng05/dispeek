import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
