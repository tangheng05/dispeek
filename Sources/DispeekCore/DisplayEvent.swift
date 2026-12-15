import CoreGraphics

public enum DisplayEvent: Equatable, Sendable {
    case connected(CGDirectDisplayID)
    case disconnected(CGDirectDisplayID)
    case modeChanged(CGDirectDisplayID)
    case mirroringChanged
    case willSleep
    case woke
    // Monitors don't answer DDC while the screens sleep.
    case screensSlept
    case screensWoke

    // Of the built-in display only mirroring matters: it can be the one that mirrors the monitor.
    public init?(_ flags: CGDisplayChangeSummaryFlags, on id: CGDirectDisplayID, isBuiltIn: Bool) {
        let mirroring = !flags.isDisjoint(with: [.mirrorFlag, .unMirrorFlag])
        if flags.contains(.beginConfigurationFlag) || (isBuiltIn && !mirroring) { return nil }
        if isBuiltIn {
            self = .mirroringChanged
        } else if !flags.isDisjoint(with: [.removeFlag, .disabledFlag]) {
            self = .disconnected(id)
        } else if !flags.isDisjoint(with: [.addFlag, .enabledFlag]) {
            self = .connected(id)
        } else if flags.contains(.setModeFlag) {
            self = .modeChanged(id)
        } else if mirroring {
            self = .mirroringChanged
        } else {
            return nil
        }
    }
}
