import AppKit
import DispeekCore
import SwiftUI

struct WelcomeView: View {
    let model: AppModel
    let done: () -> Void

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 72, height: 72)
                Text("Welcome to dispeek")
                    .font(.title2.bold())
                Text("Resolution, refresh rate and brightness for your external monitor.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("What dispeek touches")
                    .font(.headline)
                point("display", "Display modes, through the public macOS API.")
                point("lock", "One HiDPI file under /Library/Displays, only with your password. Another app's file is backed up first.")
                point("sun.max", "Brightness and contrast on the monitor, over DDC.")
                point("network.slash", "Nothing else. No network, no telemetry.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let display = model.hiDPIOffer {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(display.display.name) has no HiDPI sizes yet. Add them, then replug the monitor.")
                        .footnote()
                    Button("Add HiDPI sizes") { model.installHiDPI(on: display.id) }
                        .disabled(model.overrideRunning)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if model.betterDisplayRunning {
                Label("BetterDisplay is running. See Moving from BetterDisplay in the README before you switch.", systemImage: "exclamationmark.triangle")
                    .footnote()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button(action: done) {
                Text("Done").frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
        }
        .padding(28)
        .padding(.top, 8)
        .frame(width: 440)
    }

    private func point(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).frame(width: 20)
        }
    }
}

private extension View {
    func footnote() -> some View {
        font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

@MainActor
final class WelcomeWindow: NSObject, NSWindowDelegate {
    private static var current: WelcomeWindow?
    private let model: AppModel
    private var window: NSWindow?

    private init(model: AppModel) {
        self.model = model
    }

    static func show(model: AppModel) {
        let welcome = current ?? WelcomeWindow(model: model)
        current = welcome
        welcome.present()
    }

    private func present() {
        let window = self.window ?? makeWindow()
        self.window = window
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    private func makeWindow() -> NSWindow {
        let hosting = NSHostingController(rootView: WelcomeView(model: model) { [weak self] in self?.window?.close() })
        hosting.sizingOptions = .preferredContentSize
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable]
        window.title = "Welcome"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        return window
    }

    func windowWillClose(_ notification: Notification) {
        model.markWelcomeShown()
        // Settings may still be open.
        if !NSApp.windows.contains(where: { $0 !== notification.object as? NSWindow && $0.isVisible && $0.styleMask.contains(.titled) }) {
            NSApp.setActivationPolicy(.accessory)
        }
        window = nil
    }
}
