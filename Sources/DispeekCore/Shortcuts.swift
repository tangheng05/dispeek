import Foundation

public struct ShortcutOwner: Hashable, Sendable {
    public let display: DisplayKey
    public let preset: UUID

    public init(display: DisplayKey, preset: UUID) {
        self.display = display
        self.preset = preset
    }
}

// Who gets which shortcut while these displays are connected. The first preset to use one keeps it.
public struct ShortcutPlan: Equatable, Sendable {
    public private(set) var active: [ShortcutOwner: KeyCombo] = [:]
    public private(set) var taken: [ShortcutOwner: ShortcutOwner] = [:]
    // Saved before the rules tightened: kept, but never registered.
    public private(set) var refused: Set<ShortcutOwner> = []

    public init(_ displays: [(key: DisplayKey, presets: [Preset])]) {
        for (key, presets) in displays {
            for preset in presets {
                let owner = ShortcutOwner(display: key, preset: preset.id)
                guard let combo = preset.shortcut, combo.isValid, active[owner] == nil else { continue }
                guard combo.isAllowedAsGlobal else {
                    refused.insert(owner)
                    continue
                }
                if let first = conflict(combo, for: owner) { taken[owner] = first } else { active[owner] = combo }
            }
        }
    }

    public func conflict(_ combo: KeyCombo, for owner: ShortcutOwner) -> ShortcutOwner? {
        active.first { $0.key != owner && $0.value.sameKeys(as: combo) }?.key
    }
}

// A key press while a shortcut is being recorded.
public enum ShortcutInput: Equatable, Sendable {
    case cancel, clear, needsModifier, tooCommon
    case combo(KeyCombo)

    // `characters` are the key's own, without modifiers.
    public init(keyCode: UInt32, characters: String, command: Bool, option: Bool, control: Bool, shift: Bool) {
        let combo = KeyCombo(keyCode: keyCode, key: Self.label(keyCode, characters), command: command, option: option, control: control, shift: shift)
        switch keyCode {
        case 53: self = .cancel
        case 51 where !combo.isValid, 117 where !combo.isValid: self = .clear
        default: self = !combo.isValid ? .needsModifier : combo.isAllowedAsGlobal ? .combo(combo) : .tooCommon
        }
    }

    private static func label(_ keyCode: UInt32, _ characters: String) -> String {
        if let name = names[keyCode] { return name }
        let printable = characters.unicodeScalars.allSatisfy { $0.properties.generalCategory != .privateUse && !$0.properties.isWhitespace && $0.value >= 32 }
        return printable && !characters.isEmpty ? characters : "Key \(keyCode)"
    }

    private static let names: [UInt32: String] = [
        36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 76: "⌅", 115: "↖", 116: "⇞", 117: "⌦", 119: "↘", 121: "⇟", 123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
    ]
}
