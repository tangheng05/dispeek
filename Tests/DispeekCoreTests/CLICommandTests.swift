import Testing
@testable import DispeekCore

@Suite struct CLICommandTests {
    @Test func parsesCommands() throws {
        #expect(try CLICommand.parse([]) == .help)
        #expect(try CLICommand.parse(["--version"]) == .version)
        #expect(try CLICommand.parse(["list", "--json"]) == .list(json: true))
        #expect(try CLICommand.parse(["status"]) == .status(json: false, display: nil))
        #expect(try CLICommand.parse(["modes", "--all", "--display", "VX2756"]) == .modes(all: true, display: "VX2756"))
        #expect(try CLICommand.parse(["mode", "1920x1080", "--hidpi", "--hz", "144"])
            == .mode(size: LogicalSize(1920, 1080), density: .hidpi, rate: RefreshRate(hz: 144), display: nil))
        #expect(try CLICommand.parse(["mode", "2560×1440", "--lodpi"]) == .mode(size: LogicalSize(2560, 1440), density: .lodpi, rate: nil, display: nil))
    }

    @Test func rejectsBadInput() {
        #expect(throws: UsageError("Unknown command \"frobnicate\".")) { try CLICommand.parse(["frobnicate"]) }
        #expect(throws: UsageError("mode needs a size like 1920x1080.")) { try CLICommand.parse(["mode"]) }
        #expect(throws: UsageError("\"19x\" isn't a size like 1920x1080.")) { try CLICommand.parse(["mode", "19x"]) }
        #expect(throws: UsageError("--hz needs a number like 144.")) { try CLICommand.parse(["mode", "1920x1080", "--hz", "fast"]) }
        #expect(throws: UsageError("--hz needs a number like 144.")) { try CLICommand.parse(["mode", "1920x1080", "--hz"]) }
        #expect(throws: UsageError("Use --hidpi or --lodpi, not both.")) { try CLICommand.parse(["mode", "1920x1080", "--hidpi", "--lodpi"]) }
        #expect(throws: UsageError("Unknown option \"--loud\".")) { try CLICommand.parse(["list", "--loud"]) }
    }

    @Test func rejectsUnsafeValuesAndStrays() {
        for hz in ["nan", "inf", "1e300", "0", "-60"] {
            #expect(throws: UsageError("--hz needs a number like 144.")) { try CLICommand.parse(["mode", "1920x1080", "--hz", hz]) }
        }
        #expect(throws: UsageError("--display needs a name or id.")) { try CLICommand.parse(["status", "--display"]) }
        #expect(throws: UsageError("--display needs a name or id.")) { try CLICommand.parse(["mode", "1920x1080", "--display", "--hidpi"]) }
        #expect(throws: UsageError("--display needs a name or id.")) { try CLICommand.parse(["mode", "1920x1080", "--display"]) }
        #expect(throws: UsageError("--display needs a name or id.")) { try CLICommand.parse(["status", "--display", "--json"]) }
        #expect(throws: UsageError("--display needs a name or id.")) { try CLICommand.parse(["status", "--display", ""]) }
        #expect(throws: UsageError("Unexpected argument \"2048x1152\".")) { try CLICommand.parse(["mode", "1920x1080", "2048x1152"]) }
        #expect(throws: UsageError("Unexpected argument \"foo\".")) { try CLICommand.parse(["list", "foo"]) }
        #expect(throws: UsageError("Unknown option \"--hidpi\".")) { try CLICommand.parse(["list", "--hidpi"]) }
        #expect(throws: UsageError("Unknown option \"--hz\".")) { try CLICommand.parse(["status", "--hz", "60"]) }
    }

    @Test func statusJSON() {
        let report = StatusReport(displays: [.init(
            name: "VX2756-2K-PRO", key: "5a63-3041-1010101",
            current: .init(ModeChoice(size: LogicalSize(1920, 1080), hidpi: true, rate: RefreshRate(hz: 144))),
            savedMode: nil, keepMode: true)])
        #expect(report.json() == """
            {
              "displays" : [
                {
                  "current" : {
                    "height" : 1080,
                    "hidpi" : true,
                    "hz" : 144,
                    "width" : 1920
                  },
                  "keepMode" : true,
                  "key" : "5a63-3041-1010101",
                  "name" : "VX2756-2K-PRO",
                  "savedMode" : null
                }
              ]
            }
            """)
    }

    @Test func parsesHiDPI() throws {
        #expect(try CLICommand.parse(["hidpi", "status"]) == .hidpi(.status, sizes: nil, display: nil))
        #expect(try CLICommand.parse(["hidpi", "install", "--sizes", "1920x1080,2048x1152", "--display", "LED"])
            == .hidpi(.install, sizes: [LogicalSize(1920, 1080), LogicalSize(2048, 1152)], display: "LED"))
        #expect(try CLICommand.parse(["hidpi", "install", "--sizes", "8192x8192,1x1"]) == .hidpi(.install, sizes: [LogicalSize(8192, 8192), LogicalSize(1, 1)], display: nil))
    }

    @Test func rejectsBadHiDPI() {
        #expect(throws: UsageError("hidpi needs status, install or remove.")) { try CLICommand.parse(["hidpi"]) }
        #expect(throws: UsageError("hidpi needs status, install or remove.")) { try CLICommand.parse(["hidpi", "fix"]) }
        #expect(throws: UsageError("Unknown option \"--sizes\".")) { try CLICommand.parse(["hidpi", "remove", "--sizes", "1920x1080"]) }
        #expect(throws: UsageError("--sizes needs sizes like 1920x1080,2048x1152.")) { try CLICommand.parse(["hidpi", "install", "--sizes", "19x"]) }
        #expect(throws: UsageError("--sizes needs sizes like 1920x1080,2048x1152.")) { try CLICommand.parse(["hidpi", "install", "--sizes", "1920x1080,8193x100"]) }
        #expect(throws: UsageError("--sizes needs sizes like 1920x1080,2048x1152.")) { try CLICommand.parse(["hidpi", "install", "--sizes", "4294967296x1"]) }
    }

    @Test func parsesBrightness() throws {
        #expect(try CLICommand.parse(["brightness"]) == .brightness(nil, display: nil))
        #expect(try CLICommand.parse(["brightness", "70"]) == .brightness(.set(70), display: nil))
        #expect(try CLICommand.parse(["contrast", "+10", "--display", "VX"]) == .contrast(.up(10), display: "VX"))
        #expect(try CLICommand.parse(["brightness", "-5"]) == .brightness(.down(5), display: nil))
        #expect(throws: UsageError("brightness needs 0-100, +n or -n.")) { try CLICommand.parse(["brightness", "101"]) }
        #expect(throws: UsageError("brightness needs 0-100, +n or -n.")) { try CLICommand.parse(["brightness", "abc"]) }
        #expect(throws: UsageError("contrast needs 0-100, +n or -n.")) { try CLICommand.parse(["contrast", "abc"]) }
    }

    @Test func rejectsMalformedValues() {
        for bad in ["++5", "+-0", "+", "-", "101", "+101", "-101", "5.5"] {
            #expect(throws: UsageError("brightness needs 0-100, +n or -n.")) { try CLICommand.parse(["brightness", bad]) }
        }
    }

    @Test func parsesPreset() throws {
        #expect(try CLICommand.parse(["preset"]) == .preset(nil, display: nil))
        #expect(try CLICommand.parse(["preset", "big", "--display", "VX"]) == .preset("big", display: "VX"))
        #expect(throws: UsageError("preset takes one name; quote names with spaces.")) { try CLICommand.parse(["preset", "Big", "text"]) }
    }
}
