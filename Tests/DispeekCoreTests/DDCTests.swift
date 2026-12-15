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

    @Test func parsesValueFieldOrder() {
        #expect(DDCPacket.parse(reply(max: 300, current: 70), for: .brightness) == .value(current: 70, max: 300))
    }

    @Test func parsesUnsupported() {
        #expect(DDCPacket.parse(reply(result: 1), for: .brightness) == .unsupported)
    }

    @Test func rejectsOtherResultCodes() {
        #expect(DDCPacket.parse(reply(result: 2), for: .brightness) == .invalid)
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
        #expect(DDCPacket.percent(500, max: 255) == 100)
        #expect(DDCPacket.raw(Int.max, max: 255) == 255)
        #expect(DDCPacket.raw(-5, max: 100) == 0)
    }

    @Test(arguments: [10, 50, 100, 255]) func stepAlwaysMoves(max: Int) {
        for raw in 1..<max {
            #expect(DDCPacket.step(raw: raw, by: 1, max: max) > raw)
            #expect(DDCPacket.step(raw: raw, by: -1, max: max) < raw)
        }
        #expect(DDCPacket.step(raw: 0, by: 1, max: max) > 0)
        #expect(DDCPacket.step(raw: max, by: -1, max: max) < max)
        #expect(DDCPacket.step(raw: max, by: 1, max: max) == max)
        #expect(DDCPacket.step(raw: 0, by: -1, max: max) == 0)
        #expect(DDCPacket.step(raw: max / 2, by: 100, max: max) == max)
        #expect(DDCPacket.step(raw: max / 2, by: -100, max: max) == 0)
        #expect(DDCPacket.step(raw: max / 2, by: 0, max: max) == max / 2)
    }

    @Test func stepValues() {
        #expect(DDCPacket.step(raw: 5, by: 1, max: 10) == 6)
        #expect(DDCPacket.step(raw: 5, by: -1, max: 10) == 4)
        #expect(DDCPacket.step(raw: 5, by: 20, max: 10) == 7)
        #expect(DDCPacket.step(raw: 25, by: -1, max: 50) == 24)
        #expect(DDCPacket.step(raw: 70, by: 10, max: 100) == 80)
        #expect(DDCPacket.step(raw: 100, by: -10, max: 255) == 75)
        #expect(DDCPacket.step(raw: 300, by: -10, max: 100) == 90)
        #expect(DDCPacket.step(raw: 5, by: Int.max, max: 10) == 10)
        #expect(DDCPacket.step(raw: 5, by: 1, max: 0) == 0)
    }

    @Test func tookChange() {
        #expect(!DDCPacket.took(target: 6, old: 5, actual: 5))
        #expect(!DDCPacket.took(target: 4, old: 5, actual: 5))
        #expect(DDCPacket.took(target: 6, old: 5, actual: 6))
        #expect(DDCPacket.took(target: 50, old: 70, actual: 51))
        #expect(DDCPacket.took(target: 50, old: 70, actual: 49))
        #expect(!DDCPacket.took(target: 50, old: 70, actual: 52))
        #expect(!DDCPacket.took(target: 50, old: 70, actual: 70))
        #expect(DDCPacket.took(target: 5, old: 5, actual: 5))
    }

    @Test func tookAtFloor() {
        #expect(!DDCPacket.took(target: 0, old: 50, actual: 5))
        #expect(DDCPacket.took(target: 0, old: 50, actual: 5, floor: 5))
        #expect(DDCPacket.took(target: 0, old: 50, actual: 3, floor: 5))
        #expect(DDCPacket.took(target: 0, old: 5, actual: 5, floor: 5))
        #expect(DDCPacket.took(target: 3, old: 50, actual: 5, floor: 5))
        #expect(!DDCPacket.took(target: 0, old: 50, actual: 6, floor: 5))
        #expect(!DDCPacket.took(target: 0, old: 50, actual: 50, floor: 5))
        #expect(!DDCPacket.took(target: 20, old: 50, actual: 5, floor: 5))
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

    @Test func matcherEdgeCases() {
        let d1 = DisplayInfo(id: 1, vendor: 1, product: 2, serial: 7, name: "A", location: "loc1")
        let d2 = DisplayInfo(id: 2, vendor: 1, product: 2, serial: 8, name: "B", location: "loc2")
        let exact = ServiceCandidate(vendor: 1, product: 2, serial: 7, name: "A", location: "loc2")
        let byLocation = ServiceCandidate(vendor: 9, product: 9, serial: 0, name: nil, location: "loc1")
        #expect(ServiceMatcher.match([d1], [exact, byLocation]) == [1: 1])

        let none = ServiceCandidate(vendor: 9, product: 9, serial: 0, name: nil, location: nil)
        #expect(ServiceMatcher.match([d1, d2], [none, none]).isEmpty)
        #expect(ServiceMatcher.match([d1], [none]) == [1: 0])
    }
}
