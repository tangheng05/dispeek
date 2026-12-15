import Foundation
import Testing
@testable import DispeekCore

private let hidpi1080 = ModeChoice(size: LogicalSize(1920, 1080), hidpi: true, rate: RefreshRate(hz: 144))
private let native = ModeChoice(size: LogicalSize(2560, 1440), hidpi: false, rate: RefreshRate(hz: 144))
private let t0 = Date(timeIntervalSince1970: 1_000_000)

@Suite struct RestorePolicyTests {
    @Test func displayKeyText() {
        #expect(DisplayKey(vendor: 23139, model: 12353, serial: 16843009).description == "5a63-3041-1010101")
    }

    @Test func restoresAfterConnect() throws {
        var policy = RestorePolicy()
        let catalog = try Fixture.catalog(currentID: 854)   // macOS came back at native
        policy.connectedOrWoke(at: t0)
        guard case .switchTo(let mode) = policy.afterSettle(saved: hidpi1080, keepMode: true, catalog: catalog, at: t0 + 2) else {
            Issue.record("expected a switch"); return
        }
        #expect(mode.choice == hidpi1080)
    }

    @Test func restoreFindsModeWithNewIDs() throws {
        let shifted = try Fixture.modes().map { m in
            DisplayModeInfo(id: m.id + 5000, width: m.width, height: m.height, pixelWidth: m.pixelWidth, pixelHeight: m.pixelHeight,
                            refreshRate: m.refreshRate, ioFlags: m.ioFlags, usableForDesktopGUI: m.usableForDesktopGUI)
        }
        var policy = RestorePolicy()
        policy.connectedOrWoke(at: t0)
        let decision = policy.afterSettle(saved: hidpi1080, keepMode: true, catalog: ModeCatalog(modes: shifted, currentID: 854 + 5000), at: t0 + 2)
        guard case .switchTo(let mode) = decision else { Issue.record("expected a switch"); return }
        #expect(mode.id == 533 + 5000)
    }

    @Test func nothingToDoWhenAlreadyRight() throws {
        var policy = RestorePolicy()
        policy.connectedOrWoke(at: t0)
        #expect(policy.afterSettle(saved: hidpi1080, keepMode: true, catalog: try Fixture.catalog(), at: t0 + 2) == .none)
        #expect(policy.afterSettle(saved: hidpi1080, keepMode: false, catalog: try Fixture.catalog(currentID: 854), at: t0 + 2) == .none)
        #expect(policy.afterSettle(saved: nil, keepMode: true, catalog: try Fixture.catalog(currentID: 854), at: t0 + 2) == .none)
    }

    @Test func missingModeIsUnavailable() {
        let onlyNative = ModeCatalog(modes: [DisplayModeInfo(id: 1, width: 2560, height: 1440, pixelWidth: 2560, pixelHeight: 1440,
                                                             refreshRate: 144, ioFlags: 0x0200_0007, usableForDesktopGUI: true)], currentID: 1)
        var policy = RestorePolicy()
        policy.connectedOrWoke(at: t0)
        #expect(policy.afterSettle(saved: hidpi1080, keepMode: true, catalog: onlyNative, at: t0 + 2) == .unavailable(hidpi1080))
    }

    @Test func pausesAfterThreeCorrections() throws {
        var policy = RestorePolicy()
        let catalog = try Fixture.catalog(currentID: 854)
        for i in 0..<3 {
            policy.connectedOrWoke(at: t0 + Double(i * 10))
            if case .switchTo = policy.afterSettle(saved: hidpi1080, keepMode: true, catalog: catalog, at: t0 + Double(i * 10) + 2) {} else { Issue.record("correction \(i)") }
        }
        policy.connectedOrWoke(at: t0 + 40)
        #expect(policy.afterSettle(saved: hidpi1080, keepMode: true, catalog: catalog, at: t0 + 42) == .paused)
        policy.connectedOrWoke(at: t0 + 100)
        if case .switchTo = policy.afterSettle(saved: hidpi1080, keepMode: true, catalog: catalog, at: t0 + 102) {} else { Issue.record("window should have passed") }
    }

    @Test func userChangeElsewhereIsAdopted() {
        let policy = RestorePolicy()
        #expect(policy.modeChanged(saved: hidpi1080, keepMode: true, current: native, expected: nil, at: t0) == .adopt(native))
    }

    @Test func changesRightAfterConnectAreNotAdopted() {
        var policy = RestorePolicy()
        policy.connectedOrWoke(at: t0)
        #expect(policy.modeChanged(saved: hidpi1080, keepMode: true, current: native, expected: nil, at: t0 + 1) == .none)
        #expect(policy.modeChanged(saved: hidpi1080, keepMode: true, current: native, expected: nil, at: t0 + 6) == .adopt(native))
    }

    @Test func ownChangesAreNotAdopted() {
        let policy = RestorePolicy()
        #expect(policy.modeChanged(saved: hidpi1080, keepMode: true, current: native, expected: native, at: t0) == .none)
        #expect(policy.modeChanged(saved: hidpi1080, keepMode: false, current: native, expected: nil, at: t0) == .none)
        #expect(policy.modeChanged(saved: nil, keepMode: true, current: native, expected: nil, at: t0) == .none)
    }

    @Test func revertCountdown() {
        let rate120 = ModeChoice(size: LogicalSize(1920, 1080), hidpi: true, rate: RefreshRate(hz: 120))
        let countdown = RevertCountdown(previous: hidpi1080, proposed: rate120, startedAt: t0)
        #expect(countdown.secondsLeft(at: t0) == 15)
        #expect(countdown.secondsLeft(at: t0 + 14.2) == 1)
        #expect(countdown.isExpired(at: t0 + 14.9) == false)
        #expect(countdown.isExpired(at: t0 + 15) == true)
        #expect(countdown.secondsLeft(at: t0 + 20) == 0)
        #expect(RevertCountdown.isNeeded(from: hidpi1080, to: rate120))
        #expect(!RevertCountdown.isNeeded(from: hidpi1080, to: ModeChoice(size: LogicalSize(2048, 1152), hidpi: true, rate: RefreshRate(hz: 144))))
    }
}
