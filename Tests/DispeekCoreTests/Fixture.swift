import Foundation
import Testing
@testable import DispeekCore

enum Fixture {
    private struct File: Decodable {
        let currentModeID: Int32
        let modes: [DisplayModeInfo]
    }

    private static func load() throws -> File {
        let url = try #require(Bundle.module.url(forResource: "vx2756-hdmi-modes", withExtension: "json", subdirectory: "Fixtures"))
        return try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
    }

    static func modes() throws -> [DisplayModeInfo] { try load().modes }

    static func catalog(currentID: Int32? = nil) throws -> ModeCatalog {
        let file = try load()
        return ModeCatalog(modes: file.modes, currentID: currentID ?? file.currentModeID)
    }

    static func betterDisplayOverride() throws -> Data {
        let url = try #require(Bundle.module.url(forResource: "betterdisplay-override", withExtension: "plist", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }
}
