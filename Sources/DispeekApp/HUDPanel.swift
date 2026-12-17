import AppKit
import DispeekCore
import Observation
import SwiftUI

@MainActor
@Observable
final class HUDLevel {
    var value: Double

    init(_ value: Double) {
        self.value = value
    }
}

// dispeek's own brightness indicator: never key, never in the way of the mouse.
@MainActor
final class HUDPanel {
    static let visibleFor = Duration.milliseconds(1200)
    private let level = HUDLevel(0)
    private var panel: NSPanel?
    private var hiding: Task<Void, Never>?
    private var shows = 0

    func show(_ value: Double, on id: CGDirectDisplayID) {
        level.value = value
        let panel = self.panel ?? Self.makePanel(HUDView(level: level))
        self.panel = panel
        if let area = DisplaySystem.screen(for: id)?.frame {
            let size = panel.frame.size
            // Above the bottom center, where macOS used to show its own.
            panel.setFrameOrigin(NSPoint(x: (area.midX - size.width / 2).rounded(), y: (area.minY + 140).rounded()))
        }
        shows += 1
        // A zero-length animation replaces a fade that is still running.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            panel.animator().alphaValue = 1
        }
        panel.orderFrontRegardless()
        hiding?.cancel()
        hiding = Task { [weak self] in
            try? await Task.sleep(for: Self.visibleFor)
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    private func hide() {
        guard let panel else { return }
        let shown = shows
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return panel.orderOut(nil) }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            panel.animator().alphaValue = 0
        } completionHandler: {
            // Not if it was shown again while it faded.
            MainActor.assumeIsolated { [weak self] in if self?.shows == shown { panel.orderOut(nil) } }
        }
    }

    private static func makePanel(_ content: HUDView) -> NSPanel {
        let glass = NSGlassEffectView()
        glass.cornerRadius = 24
        let hosting = NSHostingView(rootView: content)
        glass.contentView = hosting
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: hosting.fittingSize),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.contentView = glass
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return panel
    }
}

// A sun and 16 segments; the tick marks where dimming starts, like the popover's slider.
struct HUDView: View {
    let level: HUDLevel
    private let segments = 16

    var body: some View {
        let filled = level.value / 100 * Double(segments)
        VStack(spacing: 18) {
            Image(systemName: "sun.max.fill")
                .font(.system(size: 56, weight: .regular))
                .foregroundStyle(.primary)
            HStack(spacing: 2) {
                ForEach(0..<segments, id: \.self) { index in
                    Segment(fill: min(max(filled - Double(index), 0), 1))
                }
            }
            .frame(width: 160, height: 8)
            .overlay(alignment: .bottomLeading) {
                Capsule()
                    .fill(.secondary)
                    .frame(width: 2, height: 4)
                    .offset(x: 160 * CombinedBrightness.split / 100 - 1, y: 7)
            }
        }
        .padding(.top, 28)
        .padding(.bottom, 32)
        .frame(width: 200)
        .accessibilityHidden(true)
    }
}

private struct Segment: View {
    let fill: Double

    var body: some View {
        GeometryReader { area in
            ZStack(alignment: .leading) {
                Rectangle().fill(.quaternary)
                Rectangle().fill(.primary).frame(width: area.size.width * fill)
            }
        }
        .clipShape(.rect(cornerRadius: 1))
    }
}
