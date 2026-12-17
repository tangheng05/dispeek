import Foundation
import Testing
@testable import DispeekCore

@Suite struct SettingsTests {
    @Test func settingsRoundTrip() {
        var settings = AppSettings()
        let key = DisplayKey(vendor: 23139, model: 12353, serial: 16843009)
        settings[key].savedMode = ModeChoice(size: LogicalSize(1920, 1080), hidpi: true, rate: RefreshRate(hz: 144))
        settings[key].showAllSizes = true
        #expect(AppSettings.decode(settings.encoded()) == settings)
    }

    @Test func corruptSettingsAreEmpty() {
        #expect(AppSettings.decode(Data("not json".utf8)) == AppSettings())
        #expect(AppSettings.decode(nil) == AppSettings())
    }

    @Test func missingKeysUseDefaults() throws {
        let json = #"{"displays":{"5a63-3041-1010101":{"showAllSizes":true}}}"#
        let settings = AppSettings.decode(Data(json.utf8))
        let display = settings[DisplayKey(vendor: 23139, model: 12353, serial: 16843009)]
        #expect(display.keepMode == true)
        #expect(display.keepLevels == true)
        #expect(display.saved(.brightness) == nil && display.saved(.contrast) == nil)
        #expect(display.savedMode == nil)
        #expect(display.showAllSizes == true)
    }

    @Test func oldSettingsKeepModes() throws {
        var old = AppSettings()
        let key = DisplayKey(vendor: 23139, model: 12353, serial: 16843009)
        let mode = ModeChoice(size: LogicalSize(1920, 1080), hidpi: true, rate: RefreshRate(hz: 144))
        old[key].savedMode = mode
        let object = try #require(JSONSerialization.jsonObject(with: old.encoded()) as? [String: Any])
        let stripped = try JSONSerialization.data(withJSONObject: ["displays": object["displays"] as Any])
        let settings = AppSettings.decode(stripped)
        #expect(settings[key].savedMode == mode)
        #expect(settings.overrides.isEmpty)
    }

    @Test func overrideRecordRoundTrip() {
        var settings = AppSettings()
        settings.overrides["5a63-3041"] = OverrideRecord(sha256: "ab", backup: "/b")
        #expect(AppSettings.decode(settings.encoded()) == settings)
    }

    @Test func savedLevelsRestore() {
        let key = DisplayKey(vendor: 23139, model: 12353, serial: 16843009)
        var settings = AppSettings()
        #expect(settings[key].levelToRestore(.brightness, current: 100, max: 100) == nil)
        settings[key].save(.brightness, raw: 67)
        settings[key].save(.contrast, raw: 70)
        let display = AppSettings.decode(settings.encoded())[key]
        #expect(display.levelToRestore(.brightness, current: 100, max: 100) == 67)
        #expect(display.levelToRestore(.brightness, current: 67, max: 100) == nil)
        #expect(display.levelToRestore(.contrast, current: 50, max: 100) == 70)
        #expect(display.levelToRestore(.brightness, current: 10, max: 50) == nil)
        var off = display
        off.keepLevels = false
        #expect(off.levelToRestore(.brightness, current: 100, max: 100) == nil)
    }

    @Test func softwareDimRoundTrips() {
        var settings = AppSettings()
        let key = DisplayKey(vendor: 23139, model: 12353, serial: 16843009)
        settings[key].softwareDim = 0.5
        #expect(AppSettings.decode(settings.encoded())[key].softwareDim == 0.5)
        let old = #"{"displays":{"5a63-3041-1010101":{"keepMode":false}}}"#
        let decoded = AppSettings.decode(Data(old.utf8))[key]
        #expect(decoded.keepMode == false)
        #expect(decoded.softwareDim == nil)
    }

    @Test func backlightFloorRoundTrips() {
        var settings = AppSettings()
        let key = DisplayKey(vendor: 23139, model: 12353, serial: 16843009)
        settings[key].backlightFloor = 5
        #expect(AppSettings.decode(settings.encoded()) == settings)
        let old = #"{"displays":{"5a63-3041-1010101":{"softwareDim":0.5}}}"#
        let decoded = AppSettings.decode(Data(old.utf8))[key]
        #expect(decoded.softwareDim == 0.5)
        #expect(decoded.backlightFloor == nil)
    }
}
