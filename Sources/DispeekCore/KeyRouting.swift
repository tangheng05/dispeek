// A system-defined event's data1: key code in the high 16 bits, key state in bits 8–15, repeat in bit 0.
public struct MediaKey: Equatable, Sendable {
    // Brightness up, else down.
    public let up: Bool
    // Pressed, else released.
    public let down: Bool
    public let isRepeat: Bool
}

extension MediaKey {
    public init?(data1: Int) {
        let code = (data1 & 0xFFFF_0000) >> 16
        let state = (data1 & 0xFF00) >> 8
        guard code == 2 || code == 3, state == 0xA || state == 0xB else { return nil }
        self.init(up: code == 2, down: state == 0xA, isRepeat: data1 & 1 == 1)
    }
}

public enum KeyTarget: Equatable, Sendable {
    case passThrough, external(UInt32)
}

public enum KeyRouting {
    // `answering`: external displays whose brightness dispeek knows; the built-in one is never among them.
    public static func target(enabled: Bool, pointerDisplay: UInt32?, answering: Set<UInt32>) -> KeyTarget {
        guard enabled, let id = pointerDisplay, answering.contains(id) else { return .passThrough }
        return .external(id)
    }
}
