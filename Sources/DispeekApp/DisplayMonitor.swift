import AppKit
import CoreGraphics

enum DisplayEvent: Equatable {
    case connected(CGDirectDisplayID)
    case disconnected(CGDirectDisplayID)
    case modeChanged(CGDirectDisplayID)
    case mirroringChanged
    case willSleep
    case woke
    // Monitors don't answer DDC while the screens sleep.
    case screensSlept
    case screensWoke
}

@MainActor
final class DisplayMonitor {
    private static var active: UInt?

    private let onEvent: @MainActor (DisplayEvent) -> Void
    private var sleepObservers: [any NSObjectProtocol] = []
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
        // Delivered at once: the Mac may already be asleep a turn later.
        let events: [(Notification.Name, DisplayEvent)] = [
            (NSWorkspace.willSleepNotification, .willSleep), (NSWorkspace.didWakeNotification, .woke),
            (NSWorkspace.screensDidSleepNotification, .screensSlept), (NSWorkspace.screensDidWakeNotification, .screensWoke),
        ]
        sleepObservers = events.map { name, event in
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onEvent(event) }
            }
        }
    }

    func stop() {
        guard running else { return }
        running = false
        let token = UInt(bitPattern: Unmanaged.passUnretained(self).toOpaque())
        CGDisplayRemoveReconfigurationCallback(displayCallback, UnsafeMutableRawPointer(bitPattern: token))
        if Self.active == token { Self.active = nil }
        sleepObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        sleepObservers = []
    }

    fileprivate static func deliver(token: UInt, display: CGDirectDisplayID, flags: CGDisplayChangeSummaryFlags) {
        guard active == token, let pointer = UnsafeRawPointer(bitPattern: token) else { return }
        let monitor = Unmanaged<DisplayMonitor>.fromOpaque(pointer).takeUnretainedValue()
        if flags.contains(.removeFlag) || flags.contains(.disabledFlag) {
            monitor.onEvent(.disconnected(display))
        } else if flags.contains(.addFlag) || flags.contains(.enabledFlag) {
            monitor.onEvent(.connected(display))
        } else if flags.contains(.setModeFlag) {
            monitor.onEvent(.modeChanged(display))
        } else if flags.contains(.mirrorFlag) || flags.contains(.unMirrorFlag) {
            monitor.onEvent(.mirroringChanged)
        }
    }
}

private func displayCallback(display: CGDirectDisplayID, flags: CGDisplayChangeSummaryFlags,
                             userInfo: UnsafeMutableRawPointer?) {
    guard !flags.contains(.beginConfigurationFlag), CGDisplayIsBuiltin(display) != 1, let userInfo else { return }
    let token = UInt(bitPattern: userInfo)
    Task { @MainActor in
        DisplayMonitor.deliver(token: token, display: display, flags: flags)
    }
}
