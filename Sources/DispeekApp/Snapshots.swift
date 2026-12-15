#if DEBUG
import AppKit
import SwiftUI

// `DispeekApp --snapshots <dir>` renders the popover and the keep-or-revert panel with sample data, without touching the real display or settings.
@MainActor
enum Snapshots {
    static func render(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let sample = AppModel()
        sample.loadSample()
        let foreign = AppModel()
        foreign.loadSample(foreign: true)
        let noDDC = AppModel()
        noDDC.loadSample(ddc: false)
        let empty = AppModel()
        empty.loadSample(external: false)
        let shots: [(String, AppModel, Bool, NSAppearance.Name)] = [
            ("popover", sample, false, .darkAqua),
            ("popover-light", sample, false, .aqua),
            ("popover-expanded", sample, true, .darkAqua),
            ("popover-expanded-light", sample, true, .aqua),
            ("popover-expanded-foreign", foreign, true, .darkAqua),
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
        let question = AppModel()
        question.loadSample(countdown: 12)
        if let dark = NSAppearance(named: .darkAqua) {
            // The real panel is glass too.
            let panel = KeepOrRevertView(model: question)
                .environment(\.controlActiveState, .key)
                .background(Color(nsColor: .windowBackgroundColor))
            write(view(panel, appearance: dark), to: directory.appending(path: "keep-or-revert.png"))
        }
    }

    // Hosts the view in a window far off screen, so AppKit-backed controls render too.
    private static func view(_ content: some View, appearance: NSAppearance) -> NSBitmapImageRep? {
        let hosting = NSHostingView(rootView: content)
        hosting.appearance = appearance
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -20_000, y: -20_000), size: hosting.fittingSize),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = appearance
        window.contentView = hosting
        window.orderFrontRegardless()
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
