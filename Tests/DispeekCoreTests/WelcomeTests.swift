import Testing
@testable import DispeekCore

private func mode(_ id: Int32, _ w: Int, _ h: Int, hidpi: Bool) -> DisplayModeInfo {
    DisplayModeInfo(id: id, width: w, height: h, pixelWidth: hidpi ? w * 2 : w, pixelHeight: hidpi ? h * 2 : h,
                    refreshRate: 60, ioFlags: hidpi ? 0x3 : 0x0200_0003, usableForDesktopGUI: true)
}

@Suite struct WelcomeTests {
    @Test func welcomeOffersHiDPI() {
        let without = ModeCatalog(modes: [mode(1, 2560, 1440, hidpi: false), mode(2, 1280, 720, hidpi: true)], currentID: 1)
        let with = ModeCatalog(modes: [mode(1, 2560, 1440, hidpi: false), mode(2, 1920, 1080, hidpi: true)], currentID: 1)
        #expect(Welcome.hiDPIOffer(catalogs: [without], ours: []) == 0)
        #expect(Welcome.hiDPIOffer(catalogs: [with], ours: []) == nil)
        #expect(Welcome.hiDPIOffer(catalogs: [with, without], ours: []) == 1)
        #expect(Welcome.hiDPIOffer(catalogs: [without, with], ours: []) == 0)
        #expect(Welcome.hiDPIOffer(catalogs: [ModeCatalog(modes: [], currentID: nil)], ours: []) == nil)
        #expect(Welcome.hiDPIOffer(catalogs: [without], ours: [true]) == nil)
        #expect(Welcome.hiDPIOffer(catalogs: [without, without], ours: [true, false]) == 1)
        #expect(Welcome.hiDPIOffer(catalogs: [], ours: []) == nil)
    }
}
