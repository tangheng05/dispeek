import AppKit
import DispeekCore
import SwiftUI

@MainActor
final class StatusItemController {
    private let model: AppModel
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let popover = NSPopover()
    private let hosting: NSHostingController<PopoverView>
    private let settings: SettingsWindow
    private var outsideClickMonitor: Any?
    private var lastClosed = Date.distantPast

    init(model: AppModel) {
        self.model = model
        settings = SettingsWindow(model: model)
        hosting = NSHostingController(rootView: PopoverView(model: model, visible: false))
        hosting.sizingOptions = []
        popover.behavior = .transient
        popover.animates = false
        popover.contentViewController = hosting
        item.button?.image = NSImage(systemSymbolName: "display", accessibilityDescription: nil)
        item.button?.setAccessibilityLabel("dispeek")
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        NotificationCenter.default.addObserver(forName: NSPopover.didCloseNotification, object: popover,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.lastClosed = .now
                self?.stopWatchingOutsideClicks()
                self?.setPopoverContent(visible: false)
                self?.model.popoverClosed()
            }
        }
        observe()
    }

    private func observe() {
        withObservationTracking {
            updateSummary()
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
    }

    private func updateSummary() {
        let summary = model.displays.isEmpty ? "No external display connected" : model.displays.map { state in
            state.catalog.current.map { "\(state.display.name): \(Format.choice($0.choice))" } ?? state.display.name
        }.joined(separator: "\n")
        guard let button = item.button, button.toolTip != summary else { return }
        button.toolTip = summary
        button.setAccessibilityValue(summary)
    }

    @objc private func toggle() {
        guard let button = item.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            // The icon click already closed it; don't reopen.
            guard Date.now.timeIntervalSince(lastClosed) > 0.3 else { return }
            model.popoverOpened()
            setPopoverContent(visible: true)
            fitPopover()
            // Without this the first click inside the popover only activates the app.
            NSApp.activate()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            watchOutsideClicks()
        }
    }

    private func fitPopover() {
        guard hosting.rootView.visible else { return }
        // No height proposed: the top-aligned content then reports its natural height.
        resizePopover(height: hosting.sizeThatFits(in: NSSize(width: 320, height: 0)).height)
    }

    private func resizePopover(height: CGFloat) {
        let size = NSSize(width: 320, height: height.rounded(.up))
        guard popover.contentSize != size else { return }
        // Only size changes while it's open animate; opening and closing stay instant.
        popover.animates = popover.isShown && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.contentSize = size
        popover.animates = false
    }

    // Set on the hosting view directly, so the next measurement already sees the new content.
    private func setPopoverContent(visible: Bool) {
        guard hosting.rootView.visible != visible else { return }
        hosting.rootView = PopoverView(model: model, visible: visible, openSettings: { [weak self] in
            // A turn later: closing the popover takes away the row that was just clicked.
            Task { self?.openSettings() }
        }, onResize: { [weak self] height in
            self?.resizePopover(height: height)
        })
    }

    private func openSettings() {
        popover.performClose(nil)
        settings.show()
    }

    private func watchOutsideClicks() {
        stopWatchingOutsideClicks()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.popover.performClose(nil) }
        }
    }

    private func stopWatchingOutsideClicks() {
        if let monitor = outsideClickMonitor { NSEvent.removeMonitor(monitor) }
        outsideClickMonitor = nil
    }
}
