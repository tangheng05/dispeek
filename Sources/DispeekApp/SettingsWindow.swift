import AppKit

// While it's open the app is a regular one, because macOS often won't bring an accessory app's window forward.
@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private let model: AppModel
    private let recorder: ShortcutRecorder
    private var window: NSWindow?

    init(model: AppModel) {
        self.model = model
        recorder = ShortcutRecorder(model: model)
    }

    func show() {
        let isNew = self.window == nil
        let window = self.window ?? makeWindow()
        self.window = window
        if isNew { NSApp.mainMenu = makeMenu() }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        model.settingsOpened()
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        // Otherwise the first preset's name is selected, and typing would change it.
        if isNew { window.makeFirstResponder(nil) }
    }

    private func makeWindow() -> NSWindow {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        // Leaves room for the title bar and the tabs.
        let maxHeight = (NSScreen.main?.visibleFrame.height ?? 800) - 140
        for pane in SettingsPane.allCases {
            let hosting = pane.controller(model: model, recorder: recorder, maxHeight: maxHeight)
            // The window is titled after the selected pane.
            hosting.title = pane.title
            let item = NSTabViewItem(viewController: hosting)
            item.label = pane.title
            item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: nil)
            tabs.addTabViewItem(item)
        }
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.delegate = self
        // Its size is only known after a layout.
        window.layoutIfNeeded()
        window.center()
        return window
    }

    // Keys typed elsewhere can't be recorded, and the shortcuts have to work again there.
    func windowDidResignKey(_ notification: Notification) {
        recorder.stop()
    }

    func windowWillClose(_ notification: Notification) {
        recorder.stop()
        NSApp.setActivationPolicy(.accessory)
        // A closed window's views would keep updating, so the next one is built fresh.
        Task {
            if window?.isVisible == false { window = nil }
        }
    }

    // Without it, ⌘W, ⌘Q and editing keys in text fields do nothing.
    @objc private func showFromMenu() {
        show()
    }

    private func makeMenu() -> NSMenu {
        let app = NSMenu()
        app.addItem(withTitle: "Settings…", action: #selector(showFromMenu), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "Hide dispeek", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit dispeek", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let menu = NSMenu()
        for submenu in [app, edit, window] {
            let item = NSMenuItem()
            item.submenu = submenu
            menu.addItem(item)
        }
        return menu
    }
}
