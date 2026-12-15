import CoreGraphics
import Testing
@testable import DispeekCore

@Suite struct DisplayEventTests {
    @Test(arguments: [CGDisplayChangeSummaryFlags.mirrorFlag, .unMirrorFlag, [.mirrorFlag, .setModeFlag], [.unMirrorFlag, .movedFlag]])
    func builtInMirroringCounts(flags: CGDisplayChangeSummaryFlags) {
        #expect(DisplayEvent(flags, on: 1, isBuiltIn: true) == .mirroringChanged)
    }

    @Test(arguments: [CGDisplayChangeSummaryFlags.addFlag, .removeFlag, .enabledFlag, .disabledFlag, .setModeFlag, .setMainFlag,
                      .movedFlag, .desktopShapeChangedFlag, .beginConfigurationFlag, []])
    func builtInIsOtherwiseIgnored(flags: CGDisplayChangeSummaryFlags) {
        #expect(DisplayEvent(flags, on: 1, isBuiltIn: true) == nil)
    }

    @Test(arguments: [
        (.addFlag, .connected(2)), (.enabledFlag, .connected(2)), ([.addFlag, .setModeFlag], .connected(2)),
        (.removeFlag, .disconnected(2)), (.disabledFlag, .disconnected(2)), ([.removeFlag, .addFlag], .disconnected(2)),
        (.setModeFlag, .modeChanged(2)), ([.setModeFlag, .mirrorFlag], .modeChanged(2)),
        (.mirrorFlag, .mirroringChanged), (.unMirrorFlag, .mirroringChanged),
    ] as [(CGDisplayChangeSummaryFlags, DisplayEvent)])
    func external(flags: CGDisplayChangeSummaryFlags, event: DisplayEvent) {
        #expect(DisplayEvent(flags, on: 2, isBuiltIn: false) == event)
    }

    @Test(arguments: [CGDisplayChangeSummaryFlags.movedFlag, .setMainFlag, .desktopShapeChangedFlag, .beginConfigurationFlag, []])
    func externalFlagsWithoutAnEvent(flags: CGDisplayChangeSummaryFlags) {
        #expect(DisplayEvent(flags, on: 2, isBuiltIn: false) == nil)
    }
}
