import Testing
@testable import DispeekCore

@Suite struct DDCTests {
    func checksum(_ bytes: [UInt8], seed: UInt8) -> UInt8 { bytes.reduce(seed, ^) }

    func reply(vcp: UInt8 = 0x10, result: UInt8 = 0, max: Int = 100, current: Int = 100, second: UInt8 = 0x88) -> [UInt8] {
        var body: [UInt8] = [0x6E, second, 0x02, result, vcp, 0x00, UInt8(max >> 8), UInt8(max & 255), UInt8(current >> 8), UInt8(current & 255)]
        body.append(checksum(Array(body[2...]), seed: 0x50 ^ 0x6E ^ 0x88))
        return body
    }

    @Test func getPacket() {
        #expect(DDCPacket.get(.brightness) == [0x82, 0x01, 0x10, 0xAC])
    }

    @Test func setPacket() {
        let body: [UInt8] = [0x84, 0x03, 0x10, 0x00, 0x46]
        #expect(DDCPacket.set(.brightness, 70) == body + [checksum(body, seed: 0x6E ^ 0x51)])
        let clamped: [UInt8] = [0x84, 0x03, 0x12, 0xFF, 0xFF]
        #expect(DDCPacket.set(.contrast, 70000) == clamped + [checksum(clamped, seed: 0x6E ^ 0x51)])
    }

    @Test func parsesValue() {
        #expect(DDCPacket.parse(reply(), for: .brightness) == .value(current: 100, max: 100))
        #expect(DDCPacket.parse(reply(second: 0x51), for: .brightness) == .value(current: 100, max: 100))
    }

    @Test func parsesUnsupported() {
        #expect(DDCPacket.parse(reply(result: 1), for: .brightness) == .unsupported)
    }

    @Test func rejectsEchoAndEmpty() {
        #expect(DDCPacket.parse([], for: .brightness) == .invalid)
        #expect(DDCPacket.parse([UInt8](repeating: 0, count: 11), for: .brightness) == .invalid)
        let echo = DDCPacket.get(.brightness) + [UInt8](repeating: 0, count: 7)
        #expect(DDCPacket.parse(echo, for: .brightness) == .invalid)
        var bad = reply()
        bad[10] ^= 0xFF
        #expect(DDCPacket.parse(bad, for: .brightness) == .invalid)
        #expect(DDCPacket.parse(reply(vcp: 0x12), for: .brightness) == .invalid)
    }

    @Test func percentMapping() {
        #expect(DDCPacket.percent(70, max: 100) == 70)
        #expect(DDCPacket.percent(50, max: 255) == 20)
        #expect(DDCPacket.raw(20, max: 255) == 51)
        #expect(DDCPacket.percent(5, max: 0) == 0)
    }

    @Test func combinedSplit() {
        #expect(CombinedBrightness(slider: 100) == CombinedBrightness(backlight: 1, dim: 1))
        #expect(CombinedBrightness(slider: 25) == CombinedBrightness(backlight: 0, dim: 1))
        #expect(CombinedBrightness(slider: 0) == CombinedBrightness(backlight: 0, dim: 0.25))
        #expect(CombinedBrightness(slider: 62.5).backlight == 0.5)
        #expect(CombinedBrightness.slider(backlightPercent: 50, dim: 1) == 62.5)
        #expect(CombinedBrightness.slider(backlightPercent: 0, dim: 0.625) == 12.5)
    }

    @Test func matcherPairsByScore() {
        func display(_ id: UInt32, serial: UInt32, name: String) -> DisplayInfo {
            DisplayInfo(id: id, vendor: 1, product: 2, serial: serial, name: name, location: nil)
        }
        func service(serial: UInt32, name: String) -> ServiceCandidate {
            ServiceCandidate(vendor: 1, product: 2, serial: serial, name: name, location: nil)
        }
        let displays = [display(10, serial: 100, name: "A"), display(11, serial: 200, name: "B")]
        let services = [service(serial: 200, name: "B"), service(serial: 100, name: "A")]
        #expect(ServiceMatcher.match(displays, services) == [10: 1, 11: 0])

        let lone = DisplayInfo(id: 5, vendor: 1, product: 2, serial: 9, name: "X", location: "a")
        let other = ServiceCandidate(vendor: 1, product: 2, serial: 0, name: nil, location: nil)
        #expect(ServiceMatcher.match([lone], [other]) == [5: 0])
        #expect(ServiceMatcher.match([lone], []).isEmpty)
    }
}
