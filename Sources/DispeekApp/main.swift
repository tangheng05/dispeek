import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model: AppModel
    private var statusItem: StatusItemController?

    init(safeMode: Bool) {
        model = AppModel(safeMode: safeMode)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
        statusItem = StatusItemController(model: model)
        if !model.welcomeShown {
            WelcomeWindow.show(model: model)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.revertPending()
        model.restoreGamma()
    }
}

if CLI.isInvoked(CommandLine.arguments) {
    CLI.run(Array(CommandLine.arguments.dropFirst()))
}

// Shift held at launch turns DDC off for this session.
let safeMode = NSEvent.modifierFlags.contains(.shift)
let app = NSApplication.shared

#if DEBUG
if let index = CommandLine.arguments.firstIndex(of: "--snapshots"), index + 1 < CommandLine.arguments.count {
    Snapshots.render(to: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
    exit(0)
}
#endif

let delegate = AppDelegate(safeMode: safeMode)
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
