// A global shortcut. `key` is the key's label when it was recorded, e.g. "v".
public struct KeyCombo: Codable, Equatable, Sendable {
    public let keyCode: UInt32
    public let key: String
    public let command: Bool
    public let option: Bool
    public let control: Bool
    public let shift: Bool

    public init(keyCode: UInt32, key: String, command: Bool, option: Bool, control: Bool, shift: Bool) {
        self.keyCode = keyCode
        self.key = key
        self.command = command
        self.option = option
        self.control = control
        self.shift = shift
    }

    // Shift alone would clash with ordinary typing.
    public var isValid: Bool { !key.isEmpty && (command || option || control) }

    // The label depends on the keyboard layout.
    public func sameKeys(as other: KeyCombo) -> Bool {
        keyCode == other.keyCode && carbonModifiers == other.carbonModifiers
    }

    public var display: String {
        (control ? "⌃" : "") + (option ? "⌥" : "") + (shift ? "⇧" : "") + (command ? "⌘" : "") + (key.count == 1 ? key.uppercased() : key)
    }

    // Carbon's `cmdKey`, `shiftKey`, `optionKey` and `controlKey`.
    public var carbonModifiers: UInt32 {
        (command ? 0x100 : 0) | (shift ? 0x200 : 0) | (option ? 0x800 : 0) | (control ? 0x1000 : 0)
    }
}
