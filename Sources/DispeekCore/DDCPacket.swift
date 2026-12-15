public enum VCP: UInt8, Sendable { case brightness = 0x10, contrast = 0x12 }

public enum DDCReply: Equatable, Sendable {
    case value(current: Int, max: Int), unsupported, invalid
}

public enum DDCPacket {
    static func checksum(_ bytes: [UInt8], seed: UInt8) -> UInt8 { bytes.reduce(seed, ^) }

    public static func get(_ vcp: VCP) -> [UInt8] {
        let body: [UInt8] = [0x82, 0x01, vcp.rawValue]
        return body + [checksum(body, seed: 0x6E ^ 0x51)]
    }

    public static func set(_ vcp: VCP, _ value: Int) -> [UInt8] {
        let v = UInt16(min(max(value, 0), 0xFFFF))
        let body: [UInt8] = [0x84, 0x03, vcp.rawValue, UInt8(v >> 8), UInt8(v & 0xFF)]
        return body + [checksum(body, seed: 0x6E ^ 0x51)]
    }

    public static func parse(_ reply: [UInt8], for vcp: VCP) -> DDCReply {
        guard reply.count == 11, reply[0] == 0x6E, reply[1] == 0x88 || reply[1] == 0x51,
              reply[2] == 0x02, reply[4] == vcp.rawValue,
              reply[10] == checksum(Array(reply[2..<10]), seed: 0x50 ^ 0x6E ^ 0x88) else { return .invalid }
        switch reply[3] {
        case 0: return .value(current: Int(reply[8]) << 8 | Int(reply[9]), max: Int(reply[6]) << 8 | Int(reply[7]))
        case 1: return .unsupported
        default: return .invalid
        }
    }

    public static func percent(_ raw: Int, max: Int) -> Int {
        guard max > 0 else { return 0 }
        return Int(Swift.min(100, Swift.max(0, (Double(raw) * 100 / Double(max)).rounded())))
    }

    public static func raw(_ percent: Int, max: Int) -> Int {
        guard max > 0 else { return 0 }
        let p = Swift.min(100, Swift.max(0, percent))
        return Int((Double(p) * Double(max) / 100).rounded())
    }

    // Moves at least one raw unit, so small steps work on monitors with a small range.
    public static func step(raw: Int, by percent: Int, max: Int) -> Int {
        guard max > 0 else { return 0 }
        let start = Swift.min(max, Swift.max(0, raw))
        let percent = Swift.min(100, Swift.max(-100, percent))
        var target = Int((Double(start) + Double(percent) * Double(max) / 100).rounded())
        if target == start { target += percent.signum() }
        return Swift.min(max, Swift.max(0, target))
    }

    // Monitors may round by one unit, but a change has to show, unless the monitor is already at its floor.
    public static func took(target: Int, old: Int, actual: Int, floor: Int = 0) -> Bool {
        if max(target, actual) <= floor { return true }
        return abs(actual - target) <= 1 && (target == old || actual != old)
    }
}
