import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {}

if CLI.isInvoked(CommandLine.arguments) {
    CLI.run(Array(CommandLine.arguments.dropFirst()))
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
