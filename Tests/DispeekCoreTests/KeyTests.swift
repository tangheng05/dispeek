import Foundation
import Testing
@testable import DispeekCore

@Suite struct KeyTests {
    @Test func stepsSnapToGrid() {
        #expect(BrightnessStep.next(62, up: true, fine: false) == 62.5)
        #expect(BrightnessStep.next(62, up: false, fine: false) == 56.25)
        #expect(BrightnessStep.next(62.5, up: true, fine: false) == 68.75)
        #expect(BrightnessStep.next(62.5, up: false, fine: false) == 56.25)
        #expect(BrightnessStep.next(0, up: true, fine: false) == 6.25)
    }

    @Test func fineSteps() {
        #expect(BrightnessStep.next(62, up: true, fine: true) == 62.5)
        #expect(BrightnessStep.next(62.5, up: true, fine: true) == 64.0625)
        #expect(BrightnessStep.next(62.5, up: false, fine: true) == 60.9375)
        // Sixteen fine steps make one coarse one.
        var value = 25.0
        for _ in 0..<4 { value = BrightnessStep.next(value, up: true, fine: true) }
        #expect(value == BrightnessStep.next(25, up: true, fine: false))
    }

    @Test func stepStopsAtEnds() {
        #expect(BrightnessStep.next(100, up: true, fine: false) == 100)
        #expect(BrightnessStep.next(0, up: false, fine: true) == 0)
        #expect(BrightnessStep.next(99, up: true, fine: false) == 100)
        #expect(BrightnessStep.next(1, up: false, fine: false) == 0)
        #expect(BrightnessStep.next(150, up: false, fine: false) == 93.75)
    }

    @Test func decodesMediaKeys() {
        let upPress = MediaKey(data1: 2 << 16 | 0xA << 8)
        #expect(upPress == MediaKey(up: true, down: true, isRepeat: false))
        #expect(MediaKey(data1: 3 << 16 | 0xA << 8) == MediaKey(up: false, down: true, isRepeat: false))
        #expect(MediaKey(data1: 3 << 16 | 0xB << 8) == MediaKey(up: false, down: false, isRepeat: false))
        #expect(MediaKey(data1: 2 << 16 | 0xA << 8 | 1) == MediaKey(up: true, down: true, isRepeat: true))
        // Volume up, and a state that's neither down nor up.
        #expect(MediaKey(data1: 0 << 16 | 0xA << 8) == nil)
        #expect(MediaKey(data1: 2 << 16 | 0x5 << 8) == nil)
    }

    @Test func routesKeys() {
        let answering: Set<UInt32> = [5]
        #expect(KeyRouting.target(enabled: false, pointerDisplay: 5, answering: answering) == .passThrough)
        #expect(KeyRouting.target(enabled: true, pointerDisplay: 1, answering: answering) == .passThrough)
        #expect(KeyRouting.target(enabled: true, pointerDisplay: nil, answering: answering) == .passThrough)
        #expect(KeyRouting.target(enabled: true, pointerDisplay: 7, answering: answering) == .passThrough)
        #expect(KeyRouting.target(enabled: true, pointerDisplay: 5, answering: answering) == .external(5))
    }

    @Test func brightnessKeysOffByDefault() {
        #expect(AppSettings().brightnessKeys == false)
        #expect(AppSettings.decode(Data(#"{"displays":{}}"#.utf8)).brightnessKeys == false)
        var settings = AppSettings()
        settings.brightnessKeys = true
        #expect(AppSettings.decode(settings.encoded()).brightnessKeys == true)
    }
}
