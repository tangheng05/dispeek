import Foundation
import Testing
@testable import DispeekCore

@Suite struct OverrideTests {
    @Test func encodesBothEntryForms() throws {
        let file = OverrideFile(vendor: 0x5a63, product: 0x3041, sizes: [LogicalSize(1920, 1080)])
        #expect(file.entries == [ScaleEntry(width: 3840, height: 2160, hidpi: false), ScaleEntry(width: 3840, height: 2160, hidpi: true)])
        let plist = try #require(PropertyListSerialization.propertyList(from: file.encoded(), format: nil) as? [String: Any])
        #expect(plist["DisplayVendorID"] as? Int == 23139)
        #expect(plist["DisplayProductID"] as? Int == 12353)
        let data = try #require(plist["scale-resolutions"] as? [Data])
        #expect(data.map { $0.map { String(format: "%02x", $0) }.joined() } == ["00000f0000000870", "00000f00000008700000000900200000"])
        #expect(OverrideFile(data: file.encoded()) == file)
    }

    @Test func duplicateSizesCollapse() {
        #expect(OverrideFile(vendor: 1, product: 2, sizes: [LogicalSize(1920, 1080), LogicalSize(1920, 1080)]).entries.count == 2)
    }

    @Test func decodesBetterDisplayFile() throws {
        let file = try #require(OverrideFile(data: Fixture.betterDisplayOverride()))
        #expect(file.vendor == 0x5a63 && file.product == 0x3041)
        #expect(file.entries.count == 242)
        #expect(file.entries.filter(\.hidpi).count == 81)
        #expect(file.hidpiSizes.contains(LogicalSize(1920, 1080)))
        #expect(file.hidpiSizes.contains(LogicalSize(2048, 1152)))
    }

    @Test func garbageIsNotAnOverride() {
        #expect(OverrideFile(data: Data("nope".utf8)) == nil)
    }

    @Test func paths() {
        #expect(OverrideFile.path(vendor: 0x5a63, product: 0x3041) == "/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-5a63/DisplayProductID-3041")
        #expect(OverrideFile.pairKey(vendor: 0x2b03, product: 0x94c) == "2b03-94c")
    }

    @Test func foreignFileState() throws {
        let data = try Fixture.betterDisplayOverride()
        guard case .foreign(let sizes) = OverrideState.of(data, recorded: nil) else { Issue.record("not foreign"); return }
        #expect(sizes.contains(LogicalSize(1920, 1080)))
        #expect(OverrideState.of(data, recorded: OverrideRecord(sha256: "0", backup: nil)) != .ours(sizes))
    }

    @Test func ownFileState() {
        let data = OverrideFile(vendor: 1, product: 2, sizes: [LogicalSize(1600, 900)]).encoded()
        #expect(OverrideState.of(data, recorded: OverrideRecord(sha256: OverrideFile.sha256(data), backup: nil)) == .ours([LogicalSize(1600, 900)]))
        #expect(OverrideState.of(nil, recorded: nil) == .none)
    }

    @Test func installAndRemoveCommands() {
        let path = OverrideFile.path(vendor: 0x5a63, product: 0x3041)
        #expect(OverrideCommand.install(from: "/tmp/x/o.plist", to: path) ==
            "mkdir -p '/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-5a63' && install -m 0644 -o root -g wheel '/tmp/x/o.plist' '\(path)'")
        #expect(OverrideCommand.remove(path) ==
            "rm -f '\(path)' && (rmdir '/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-5a63' 2>/dev/null || true)")
        #expect(OverrideCommand.appleScript(#"echo "a\b""#) == #"do shell script "echo \"a\\b\"" with administrator privileges"#)
    }

    @Test func commandRejectsUnsafePaths() {
        #expect(OverrideCommand.install(from: "/tmp/it's", to: "/x/y") == nil)
        #expect(OverrideCommand.install(from: "/tmp/a\nb", to: "/x/y") == nil)
        #expect(OverrideCommand.remove("relative/path") == nil)
        #expect(OverrideCommand.install(from: "/x/a'\u{301}", to: "/x/y") == nil)
        #expect(OverrideCommand.remove("/x/a\r\nb") == nil)
        #expect(OverrideCommand.remove("/y") == nil)
    }
}
