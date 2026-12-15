import AppKit
import CoreGraphics

enum DisplayEvent: Equatable {
    case connected(CGDirectDisplayID)
    case disconnected(CGDirectDisplayID)
    case modeChanged(CGDirectDisplayID)
    case woke
}

@MainActor
final class DisplayMonitor {
    private static var active: UInt?

    private let onEvent: @MainActor (DisplayEvent) -> Void
    private var wakeObserver: (any NSObjectProtocol)?
    private var running = false

    init(onEvent: @escaping @MainActor (DisplayEvent) -> Void) {
        self.onEvent = onEvent
    }

    isolated deinit {
        stop()
    }

    func start() {
        guard !running else { return }
        running = true
        let token = UInt(bitPattern: Unmanaged.passUnretained(self).toOpaque())
        Self.active = token
        CGDisplayRegisterReconfigurationCallback(displayCallback, UnsafeMutableRawPointer(bitPattern: token))
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.onEvent(.woke) }
        }
    }

    func stop() {
        guard running else { return }
        running = false
        let token = UInt(bitPattern: Unmanaged.passUnretained(self).toOpaque())
        CGDisplayRemoveReconfigurationCallback(displayCallback, UnsafeMutableRawPointer(bitPattern: token))
        if Self.active == token { Self.active = nil }
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
    }

    fileprivate static func deliver(token: UInt, display: CGDirectDisplayID, flags: CGDisplayChangeSummaryFlags) {
        guard active == token, let pointer = UnsafeRawPointer(bitPattern: token) else { return }
        let monitor = Unmanaged<DisplayMonitor>.fromOpaque(pointer).takeUnretainedValue()
        guard CGDisplayIsBuiltin(display) == 0 else { return }
        if flags.contains(.removeFlag) || flags.contains(.disabledFlag) {
            monitor.onEvent(.disconnected(display))
        } else if flags.contains(.addFlag) || flags.contains(.enabledFlag) {
            monitor.onEvent(.connected(display))
        } else if flags.contains(.setModeFlag) {
            monitor.onEvent(.modeChanged(display))
        }
    }
}

private func displayCallback(display: CGDirectDisplayID, flags: CGDisplayChangeSummaryFlags,
                             userInfo: UnsafeMutableRawPointer?) {
    guard !flags.contains(.beginConfigurationFlag), let userInfo else { return }
    let token = UInt(bitPattern: userInfo)
    Task { @MainActor in
        DisplayMonitor.deliver(token: token, display: display, flags: flags)
    }
}
