import AppKit
import DispeekCore
import SwiftUI

// Asks on the changed display whether to keep a new refresh rate, without activating the app.
@MainActor
final class KeepOrRevertPanel {
    private weak var model: AppModel?
    private var panel: NSPanel?
    private var display: CGDirectDisplayID?
    private var screenObserver: (any NSObjectProtocol)?

    init(model: AppModel) {
        self.model = model
    }

    func show(on id: CGDirectDisplayID) {
        guard let model else { return }
        display = id
        let panel = self.panel ?? Self.makePanel(KeepOrRevertView(model: model))
        self.panel = panel
        center()
        panel.orderFrontRegardless()
        panel.makeKey()
        guard screenObserver == nil else { return }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.center() }
        }
    }

    func close() {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        panel?.orderOut(nil)
        // Let go a turn later: this can run inside one of the panel's own button actions.
        Task { [weak self] in
            if self?.panel?.isVisible == false { self?.panel = nil }
        }
    }

    private func center() {
        guard let panel, let display, let size = panel.contentView?.fittingSize,
              let area = (DisplaySystem.screen(for: display) ?? NSScreen.main)?.visibleFrame else { return }
        let origin = NSPoint(x: (area.midX - size.width / 2).rounded(), y: (area.midY - size.height / 2).rounded())
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    private static func makePanel(_ content: KeepOrRevertView) -> NSPanel {
        let glass = NSGlassEffectView()
        glass.cornerRadius = 24
        glass.contentView = NSHostingView(rootView: content)
        let panel = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.contentView = glass
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        return panel
    }
}

// Borderless panels can't become key by default, and Return and Esc need it.
private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

struct KeepOrRevertView: View {
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let proposed = model.countdown?.countdown.proposed {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Keep \(Format.choice(proposed))?")
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Reverting in \(model.secondsLeft) s")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(model.secondsLeft)))
                        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: model.secondsLeft)
                        .accessibilityLabel("Reverting in \(model.secondsLeft) seconds")
                }
                HStack(spacing: 8) {
                    Spacer()
                    Button("Revert") { model.revertPending() }
                        .keyboardShortcut(.cancelAction)
                    Button("Keep") { model.keepPending() }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(14)
            .frame(width: 320)
        }
    }
}
