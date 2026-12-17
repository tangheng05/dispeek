#if DEBUG
import AppKit
import DispeekCore
import SwiftUI

// `DispeekApp --snapshots <dir>` renders the popover, the settings and the keep-or-revert panel with sample data, without touching the real display or settings.
@MainActor
enum Snapshots {
    static func render(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let sample = model()
        sample.loadSample()
        let foreign = model()
        foreign.loadSample(foreign: true)
        let noDDC = model()
        noDDC.loadSample(ddc: false)
        let empty = model()
        empty.loadSample(external: false)
        let presets = model()
        presets.loadSample(presets: [
            Preset(name: "Work", size: LogicalSize(1920, 1080), hidpi: true, brightness: 62, contrast: 70),
            Preset(name: "Night", brightness: 15),
            Preset(name: "Photos", size: LogicalSize(2560, 1440), hidpi: false, rate: RefreshRate(hz: 60), brightness: 80, contrast: 75),
            Preset(name: "Old monitor", size: LogicalSize(3008, 1692), hidpi: true),
        ], notice: "\"Old monitor\" needs 3008 × 1692 HiDPI, which VX2756-2K-PRO doesn't offer right now.")
        let shots: [(String, AppModel, Bool, NSAppearance.Name)] = [
            ("popover", sample, false, .darkAqua),
            ("popover-light", sample, false, .aqua),
            ("popover-expanded", sample, true, .darkAqua),
            ("popover-expanded-light", sample, true, .aqua),
            ("popover-expanded-foreign", foreign, true, .darkAqua),
            ("popover-presets", presets, false, .darkAqua),
            ("popover-presets-light", presets, false, .aqua),
            ("popover-no-ddc", noDDC, false, .darkAqua),
            ("popover-empty", empty, false, .darkAqua),
        ]
        for (name, model, expanded, appearance) in shots {
            guard let appearance = NSAppearance(named: appearance) else { continue }
            // The real popover is glass; a plain background stands in for it here.
            let popover = PopoverView(model: model, visible: true, initiallyExpanded: expanded)
                .environment(\.controlActiveState, .key)
                .background(Color(nsColor: .windowBackgroundColor))
            write(view(popover, appearance: appearance), to: directory.appending(path: "\(name).png"))
        }
        let settings = model()
        let keys = [("1", 18), ("2", 19), ("3", 20)].map { KeyCombo(keyCode: $0.1, key: $0.0, command: true, option: false, control: true, shift: false) }
        let list = [
            Preset(name: "Work", size: LogicalSize(1920, 1080), hidpi: true, brightness: 62, contrast: 70, shortcut: keys[0]),
            Preset(name: "Night", brightness: 15, shortcut: keys[1]),
            Preset(name: "Old monitor", size: LogicalSize(3008, 1692), hidpi: true, shortcut: keys[2]),
            Preset(name: "Photos", size: LogicalSize(2560, 1440), hidpi: false, contrast: 75),
        ]
        settings.loadSample(presets: list, problems: [list[2].id: "Another app already uses this shortcut."])
        let permission = model()
        permission.loadSample(keysNeedPermission: true)
        let panes: [(String, AppModel, SettingsPane)] = [
            ("settings-displays", settings, .displays), ("settings-displays-foreign", foreign, .displays),
            ("settings-displays-empty", empty, .displays), ("settings-general", settings, .general),
            ("settings-general-keys", permission, .general),
        ]
        for (name, model, pane) in panes {
            for (suffix, appearance) in [("", NSAppearance.Name.darkAqua), ("-light", .aqua)] {
                guard let appearance = NSAppearance(named: appearance) else { continue }
                let content = pane.controller(model: model, recorder: ShortcutRecorder(model: model), maxHeight: 2000)
                write(view(content.view, appearance: appearance), to: directory.appending(path: "\(name)\(suffix).png"))
            }
        }
        // For the README: no notices or errors.
        let readme = model()
        readme.loadSample(presets: Array(list.prefix(2)) + [list[3]])
        for (suffix, appearance) in [("", NSAppearance.Name.darkAqua), ("-light", .aqua)] {
            guard let appearance = NSAppearance(named: appearance) else { continue }
            let popover = PopoverView(model: readme, visible: true, initiallyExpanded: false)
                .environment(\.controlActiveState, .key)
                .background(Color(nsColor: .windowBackgroundColor))
            write(view(popover, appearance: appearance), to: directory.appending(path: "readme-popover\(suffix).png"))
            let content = SettingsPane.displays.controller(model: readme, recorder: ShortcutRecorder(model: readme), maxHeight: 2000)
            write(view(content.view, appearance: appearance), to: directory.appending(path: "readme-settings\(suffix).png"))
        }
        for (suffix, appearance) in [("", NSAppearance.Name.darkAqua), ("-light", .aqua)] {
            guard let appearance = NSAppearance(named: appearance) else { continue }
            // The real one is glass. A value that partly fills a segment, as fine steps do.
            let hud = HUDView(level: HUDLevel(57.8))
                .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 24))
                .padding(20)
            write(view(hud, appearance: appearance), to: directory.appending(path: "hud\(suffix).png"))
        }
        let bare = model()
        bare.loadSample(hidpiMissing: true)
        for (name, shown) in [("welcome", sample), ("welcome-hidpi", bare)] {
            for (suffix, appearance) in [("", NSAppearance.Name.darkAqua), ("-light", .aqua)] {
                guard let appearance = NSAppearance(named: appearance) else { continue }
                let welcome = WelcomeView(model: shown, done: {}).background(Color(nsColor: .windowBackgroundColor))
                write(view(welcome, appearance: appearance), to: directory.appending(path: "\(name)\(suffix).png"))
            }
        }
        let question = model()
        question.loadSample(countdown: 12)
        if let dark = NSAppearance(named: .darkAqua) {
            // The real panel is glass too.
            let panel = KeepOrRevertView(model: question)
                .environment(\.controlActiveState, .key)
                .background(Color(nsColor: .windowBackgroundColor))
            write(view(panel, appearance: dark), to: directory.appending(path: "keep-or-revert.png"))
        }
    }

    // Not the app's own settings, so nothing here can change them.
    private static func model() -> AppModel {
        AppModel(store: SettingsStore(defaults: UserDefaults(suiteName: "dispeek.snapshots") ?? UserDefaults()))
    }

    // Hosts the view in a window far off screen, so AppKit-backed controls render too.
    private static func view(_ content: some View, appearance: NSAppearance) -> NSBitmapImageRep? {
        view(NSHostingView(rootView: content), appearance: appearance)
    }

    private static func view(_ hosting: NSView, appearance: NSAppearance) -> NSBitmapImageRep? {
        hosting.appearance = appearance
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -20_000, y: -20_000), size: hosting.fittingSize),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = appearance
        window.contentView = hosting
        window.orderFrontRegardless()
        // Like the real window: no text field starts selected.
        window.makeFirstResponder(nil)
        RunLoop.main.run(until: .now + 0.3)
        // Measured again in the window: controls outside one report other sizes.
        window.setContentSize(hosting.fittingSize)
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now + 0.3)
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return nil }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        window.orderOut(nil)
        return rep
    }

    private static func write(_ rep: NSBitmapImageRep?, to url: URL) {
        guard let data = rep?.representation(using: .png, properties: [:]) else {
            print("Couldn't render \(url.lastPathComponent)")
            return
        }
        try? data.write(to: url)
        print("Wrote \(url.lastPathComponent)")
    }
}
#endif
