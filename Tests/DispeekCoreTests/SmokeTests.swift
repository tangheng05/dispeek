import Foundation
import Testing
@testable import DispeekCore

@Suite struct SmokeTests {
    @Test func bundleID() {
        #expect(Dispeek.bundleID == "io.github.tangheng05.dispeek")
    }

    @Test func fixtureIsBundled() throws {
        let url = try #require(Bundle.module.url(forResource: "vx2756-hdmi-modes", withExtension: "json", subdirectory: "Fixtures"))
        #expect(try Data(contentsOf: url).count > 100_000)
    }
}
