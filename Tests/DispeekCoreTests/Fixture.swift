import Foundation
import Testing
@testable import DispeekCore

enum Fixture {
    private struct File: Decodable {
        let currentModeID: Int32
        let modes: [DisplayModeInfo]
    }

    static func catalog() throws -> ModeCatalog {
        let url = try #require(Bundle.module.url(forResource: "vx2756-hdmi-modes", withExtension: "json", subdirectory: "Fixtures"))
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
        return ModeCatalog(modes: file.modes, currentID: file.currentModeID)
    }
}
