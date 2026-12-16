import Foundation
import Testing
@testable import DispeekCore

@Suite struct PresetTests {
    private let key = DisplayKey(vendor: 23139, model: 12353, serial: 16843009)

    @Test func defaultPresetsOnce() throws {
        let defaults = Preset.defaults(native: LogicalSize(2560, 1440))
        #expect(defaults.map(\.name) == ["Big text", "More space"])
        #expect(defaults.map(\.size) == [LogicalSize(1920, 1080), LogicalSize(2048, 1152)])
        #expect(defaults.allSatisfy { $0.hidpi == true && $0.rate == nil && $0.brightness == nil && $0.contrast == nil })
        // Computed again each time, so they need the same IDs.
        #expect(defaults == Preset.defaults(native: LogicalSize(2560, 1440)))
        #expect(defaults[0].id != defaults[1].id)

        var settings = AppSettings()
        settings[key].presets = []
        #expect(AppSettings.decode(settings.encoded())[key].presets == [])
        let old = AppSettings.decode(Data(#"{"displays":{"5a63-3041-1010101":{"softwareDim":0.5}}}"#.utf8))[key]
        #expect(old.softwareDim == 0.5)
        #expect(old.presets == nil)
    }

    @Test func presetsRoundTrip() {
        var settings = AppSettings()
        settings[key].presets = [
            Preset(name: "Night", size: LogicalSize(2048, 1152), hidpi: true, rate: RefreshRate(hz: 59.95), brightness: 20, contrast: 60,
                   shortcut: KeyCombo(keyCode: 45, key: "n", command: true, option: true, control: false, shift: false)),
            Preset(name: "Bright", brightness: 100),
        ]
        #expect(AppSettings.decode(settings.encoded()) == settings)
    }

    @Test func defaultsNeedTheirSize() throws {
        var settings = DisplaySettings()
        #expect(settings.shownPresets(in: try Fixture.catalog()).map(\.name) == ["Big text", "More space"])
        let lodpi = ModeCatalog(modes: try Fixture.modes().filter { !$0.isHiDPI }, currentID: nil)
        #expect(settings.shownPresets(in: lodpi).isEmpty)
        // The user's own stay, so a missing size can be explained.
        settings.presets = Preset.defaults(native: LogicalSize(2560, 1440))
        #expect(settings.shownPresets(in: lodpi).count == 2)
        settings.presets = []
        #expect(settings.shownPresets(in: try Fixture.catalog()).isEmpty)
    }

    @Test func presetNeedsItsMode() throws {
        let catalog = try Fixture.catalog()
        let big = Preset(name: "Big text", size: LogicalSize(1920, 1080), hidpi: true)
        let mode = try #require(try big.resolve(in: catalog).get())
        #expect(mode.size == LogicalSize(1920, 1080) && mode.isHiDPI)
        #expect(mode.rate == catalog.current?.rate)
        #expect(Preset(name: "Odd", size: LogicalSize(1234, 567)).resolve(in: catalog) == .failure(.noSuchSize(LogicalSize(1234, 567))))
        var fast = big
        fast.rate = RefreshRate(hz: 500)
        #expect(throws: ResolveError.self) { try fast.resolve(in: catalog).get() }
        #expect(Preset(name: "Dark", brightness: 10).resolve(in: catalog) == .success(nil))
    }

    @Test func activePreset() throws {
        let start = try Fixture.catalog()
        let big = Preset(name: "Big text", size: LogicalSize(1920, 1080), hidpi: true)
        let mode = try #require(try big.resolve(in: start).get())
        let catalog = try Fixture.catalog(currentID: mode.id)
        #expect(big.isActive(in: catalog, brightness: nil, contrast: nil))

        var other = big
        other.size = LogicalSize(2048, 1152)
        #expect(!other.isActive(in: catalog, brightness: nil, contrast: nil))
        other = big
        other.rate = RefreshRate(hz: 60)
        #expect(!other.isActive(in: catalog, brightness: nil, contrast: nil))

        var lit = big
        lit.brightness = 40
        lit.contrast = 70
        #expect(lit.isActive(in: catalog, brightness: 40.3, contrast: 70))
        #expect(!lit.isActive(in: catalog, brightness: 41, contrast: 70))
        #expect(!lit.isActive(in: catalog, brightness: 40, contrast: 71))
        #expect(!lit.isActive(in: catalog, brightness: nil, contrast: 70))
        #expect(!Preset(name: "Nothing").isActive(in: catalog, brightness: 40, contrast: 70))
    }

    @Test func findPreset() {
        let presets = ["Big text", "More space", "More", "Movie"].map { Preset(name: $0) }
        #expect(Preset.find("big TEXT", in: presets)?.name == "Big text")
        #expect(Preset.find("b", in: presets)?.name == "Big text")
        #expect(Preset.find("more", in: presets)?.name == "More")
        #expect(Preset.find("mo", in: presets) == nil)
        #expect(Preset.find("space", in: presets) == nil)
        #expect(Preset.find("", in: [presets[0]]) == nil)
        #expect(Preset.find("more", in: presets + [Preset(name: "MORE")]) == nil)
    }

    @Test func editingSavesTheDefaultsFirst() throws {
        let catalog = try Fixture.catalog()
        var settings = DisplaySettings()
        settings.editPresets(in: catalog) { _ in }
        #expect(settings.presets == nil)
        let ids = settings.shownPresets(in: catalog).map(\.id)
        settings.editPresets(in: catalog) { $0.update(ids[0]) { $0.rename(to: "  Reading ") } }
        #expect(settings.presets?.map(\.name) == ["Reading", "More space"])
        #expect(settings.presets?.map(\.id) == ids)
        settings.editPresets(in: catalog) { $0.update(ids[0]) { $0.rename(to: " ") } }
        #expect(settings.presets?[0].name == "Reading")
        settings.editPresets(in: catalog) { $0.removeAll() }
        #expect(settings.presets == [])
        #expect(settings.shownPresets(in: catalog).isEmpty)
    }

    @Test func reorderPresets() {
        var presets = ["A", "B", "C"].map { Preset(name: $0) }
        let first = presets[0].id
        presets.move(first, by: 1)
        #expect(presets.map(\.name) == ["B", "A", "C"])
        presets.move(first, by: 1)
        presets.move(first, by: 1)
        #expect(presets.map(\.name) == ["B", "C", "A"])
        presets.move(presets[0].id, by: -1)
        presets.move(UUID(), by: 1)
        presets.update(UUID()) { $0.name = "?" }
        #expect(presets.map(\.name) == ["B", "C", "A"])
    }

    @Test func presetFromCurrentState() throws {
        let catalog = try Fixture.catalog()
        let current = try #require(catalog.current)
        let preset = Preset(name: "Now", mode: current, brightness: 61.75, contrast: 70)
        #expect(preset.size == current.size && preset.hidpi == current.isHiDPI && preset.brightness == 62 && preset.contrast == 70)
        // A fixed rate would ask to keep it later.
        #expect(preset.rate == nil)
        #expect(preset.isActive(in: catalog, brightness: 61.75, contrast: 70))
        #expect([Preset]().freeName == "New preset")
        #expect([Preset(name: "new Preset"), Preset(name: "New preset 3")].freeName == "New preset 2")
        #expect([Preset(name: "New preset"), Preset(name: "New preset 2")].freeName == "New preset 3")
    }

    @Test func summaries() {
        #expect(Preset(name: "A", size: LogicalSize(1920, 1080), hidpi: true).summary() == "1920×1080 HiDPI")
        #expect(Preset(name: "A", size: LogicalSize(2560, 1440), hidpi: false, rate: RefreshRate(hz: 60), brightness: 20, contrast: 60).summary()
            == "2560×1440, 60 Hz, brightness 20 %, contrast 60 %")
        #expect(Preset(name: "A", brightness: 100).summary() == "brightness 100 %")
    }
}
