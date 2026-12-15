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
        #expect(display.savedMode == nil)
        #expect(display.showAllSizes == true)
    }
}
