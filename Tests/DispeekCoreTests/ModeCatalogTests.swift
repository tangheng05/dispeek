import Testing
@testable import DispeekCore

private func mode(_ id: Int32, _ w: Int, _ h: Int, hidpi: Bool, hz: Double, native: Bool = false, usable: Bool = true) -> DisplayModeInfo {
    DisplayModeInfo(id: id, width: w, height: h, pixelWidth: hidpi ? w * 2 : w, pixelHeight: hidpi ? h * 2 : h,
                    refreshRate: hz, ioFlags: native ? 0x0200_0003 : 0x3, usableForDesktopGUI: usable)
}

@Suite struct ModeCatalogTests {
    @Test func fixtureBasics() throws {
        let catalog = try Fixture.catalog()
        #expect(catalog.usable.count == 858)
        #expect(catalog.native == LogicalSize(2560, 1440))
        #expect(catalog.current?.choice == ModeChoice(size: LogicalSize(1920, 1080), hidpi: true, rate: RefreshRate(hz: 144)))
    }

    @Test func defaultFavoritesFor1440p() {
        #expect(ModeCatalog.defaultFavorites(native: LogicalSize(2560, 1440))
            == [LogicalSize(1600, 900), LogicalSize(1920, 1080), LogicalSize(2048, 1152), LogicalSize(2304, 1296)])
        #expect(ModeCatalog.defaultFavorites(native: LogicalSize(3840, 2160))
            == [LogicalSize(2400, 1350), LogicalSize(2880, 1620), LogicalSize(3072, 1728), LogicalSize(3456, 1944)])
    }

    @Test func hiDPIAboveHalf() throws {
        #expect(try Fixture.catalog().hasHiDPIAboveHalf)
        let halfOnly = ModeCatalog(modes: [mode(1, 2560, 1440, hidpi: false, hz: 144, native: true), mode(2, 1280, 720, hidpi: true, hz: 144)], currentID: 1)
        #expect(!halfOnly.hasHiDPIAboveHalf)
        #expect(!ModeCatalog(modes: [mode(1, 1920, 1080, hidpi: true, hz: 60)], currentID: nil).hasHiDPIAboveHalf)
    }

    @Test func curatedSizes() throws {
        let catalog = try Fixture.catalog()
        let options = catalog.sizeOptions(favorites: ModeCatalog.defaultFavorites(native: LogicalSize(2560, 1440)), showAll: false)
        #expect(options.map(\.size) == [LogicalSize(1600, 900), LogicalSize(1920, 1080), LogicalSize(2048, 1152), LogicalSize(2304, 1296), LogicalSize(2560, 1440)])
        #expect(options.map(\.hidpi) == [true, true, true, true, false])
        #expect(options.filter(\.isCurrent).map(\.size) == [LogicalSize(1920, 1080)])
        #expect(options.last?.isNative == true)
    }

    @Test func allSizes() throws {
        let options = try Fixture.catalog().sizeOptions(favorites: [], showAll: true)
        #expect(options.count == 134)
        #expect(options.first?.size == LogicalSize(800, 600))
        #expect(options.first { $0.size == LogicalSize(1920, 1080) }?.hidpi == true)
    }

    @Test func currentModeIsListedEvenIfNotAFavorite() {
        let catalog = ModeCatalog(modes: [mode(1, 2560, 1440, hidpi: false, hz: 144, native: true), mode(2, 1700, 956, hidpi: true, hz: 144)], currentID: 2)
        #expect(catalog.sizeOptions(favorites: [], showAll: false).map(\.size) == [LogicalSize(1700, 956), LogicalSize(2560, 1440)])
    }

    @Test func ratesHighestFirst() throws {
        let catalog = try Fixture.catalog()
        #expect(catalog.rates(for: LogicalSize(1920, 1080), hidpi: true).map(\.hz) == [144, 120, 100, 60])
        #expect(catalog.rates(for: LogicalSize(1920, 1080), hidpi: false).map(\.hz) == [144, 120, 100, 60, 50])
    }

    @Test func ratesRoundToCentihertz() {
        #expect(RefreshRate(hz: 143.999) == RefreshRate(hz: 144))
        #expect(RefreshRate(hz: 59.9401) == RefreshRate(hz: 59.94))
        #expect(RefreshRate(hz: 59.94) != RefreshRate(hz: 60))
    }

    @Test func rateLabels() {
        #expect(RefreshRate(hz: 144).description == "144 Hz")
        #expect(RefreshRate(hz: 59.94).description == "59.94 Hz")
    }

    @Test func resolveKeepsCurrentRate() throws {
        let catalog = try Fixture.catalog()
        let mode = try catalog.resolve(size: LogicalSize(2048, 1152), hidpi: nil, rate: nil).get()
        #expect(mode.choice == ModeChoice(size: LogicalSize(2048, 1152), hidpi: true, rate: RefreshRate(hz: 144)))
    }

    @Test func resolveFallsBackToHighestRate() throws {
        let catalog = ModeCatalog(modes: [mode(1, 1920, 1080, hidpi: true, hz: 60), mode(2, 1920, 1080, hidpi: true, hz: 120),
                                          mode(3, 2560, 1440, hidpi: false, hz: 144, native: true)], currentID: 3)
        #expect(try catalog.resolve(size: LogicalSize(1920, 1080), hidpi: true, rate: nil).get().id == 2)
    }

    @Test func resolveErrors() throws {
        let catalog = try Fixture.catalog()
        #expect(catalog.resolve(size: LogicalSize(1000, 1000), hidpi: nil, rate: nil) == .failure(.noSuchSize(LogicalSize(1000, 1000))))
        #expect(catalog.resolve(size: LogicalSize(2560, 1440), hidpi: true, rate: nil) == .failure(.noSuchDensity(LogicalSize(2560, 1440), hidpi: true)))
        #expect(catalog.resolve(size: LogicalSize(1920, 1080), hidpi: true, rate: RefreshRate(hz: 185))
            == .failure(.noSuchRate(RefreshRate(hz: 185), available: [144, 120, 100, 60].map { RefreshRate(hz: $0) })))
    }

    @Test func unusableModesAreIgnored() {
        let catalog = ModeCatalog(modes: [mode(1, 1920, 1080, hidpi: true, hz: 144, usable: false)], currentID: nil)
        #expect(catalog.usable.isEmpty)
        #expect(catalog.mode(for: ModeChoice(size: LogicalSize(1920, 1080), hidpi: true, rate: RefreshRate(hz: 144))) == nil)
    }

    @Test func formatting() {
        #expect(Format.choice(ModeChoice(size: LogicalSize(1920, 1080), hidpi: true, rate: RefreshRate(hz: 144))) == "1920×1080 HiDPI · 144 Hz")
        #expect(Format.choice(ModeChoice(size: LogicalSize(2560, 1440), hidpi: false, rate: RefreshRate(hz: 144))) == "2560×1440 · 144 Hz")
        #expect(LogicalSize(parsing: "1920x1080") == LogicalSize(1920, 1080))
        #expect(LogicalSize(parsing: "1920×1080") == LogicalSize(1920, 1080))
        #expect(LogicalSize(parsing: "19x") == nil)
    }
}
