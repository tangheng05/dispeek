import Foundation
import Testing
@testable import DispeekCore

@Suite struct ShortcutTests {
    private let home = DisplayKey(vendor: 1, model: 2, serial: 3), office = DisplayKey(vendor: 1, model: 2, serial: 4)
    private let one = KeyCombo(keyCode: 18, key: "1", command: true, option: false, control: true, shift: false)
    private let two = KeyCombo(keyCode: 19, key: "2", command: true, option: false, control: true, shift: false)

    @Test func firstPresetKeepsTheShortcut() {
        let a = Preset(name: "A", shortcut: one), b = Preset(name: "B", shortcut: two), none = Preset(name: "None")
        // The same keys on another layout.
        let again = Preset(name: "C", shortcut: KeyCombo(keyCode: 18, key: "&", command: true, option: false, control: true, shift: false))
        let plan = ShortcutPlan([(home, [a, b, none]), (office, [again])])
        let owner = ShortcutOwner(display: home, preset: a.id)
        #expect(plan.active == [owner: one, ShortcutOwner(display: home, preset: b.id): two])
        #expect(plan.taken == [ShortcutOwner(display: office, preset: again.id): owner])
        // Once the other display is gone it works.
        #expect(ShortcutPlan([(office, [again])]).active.count == 1)
    }

    @Test func oldPlainCommandShortcutsAreNotRegistered() {
        let old = Preset(name: "Old", shortcut: KeyCombo(keyCode: 18, key: "1", command: true, option: false, control: false, shift: false))
        let plan = ShortcutPlan([(home, [old])])
        #expect(plan.active.isEmpty && plan.refused == [ShortcutOwner(display: home, preset: old.id)])
    }

    // Identical monitors share their presets, and untouched defaults have the same IDs everywhere.
    @Test func sharedPresetsDoNotConflict() {
        let a = Preset(name: "A", shortcut: one)
        let same = ShortcutPlan([(home, [a]), (home, [a])])
        #expect(same.active.count == 1 && same.taken.isEmpty)
        let other = ShortcutPlan([(home, [a]), (office, [a])])
        #expect(other.active.count == 1 && other.taken.count == 1)
    }

    @Test func conflictSkipsItself() {
        let a = Preset(name: "A", shortcut: one), b = Preset(name: "B")
        let plan = ShortcutPlan([(home, [a, b])])
        let first = ShortcutOwner(display: home, preset: a.id), second = ShortcutOwner(display: home, preset: b.id)
        #expect(plan.conflict(one, for: second) == first)
        #expect(plan.conflict(one, for: first) == nil)
        #expect(plan.conflict(two, for: second) == nil)
    }

    @Test func recordedKeys() {
        func press(_ code: UInt32, _ characters: String, command: Bool = false, option: Bool = false, control: Bool = false, shift: Bool = false) -> ShortcutInput {
            ShortcutInput(keyCode: code, characters: characters, command: command, option: option, control: control, shift: shift)
        }
        #expect(press(53, "\u{1b}") == .cancel)
        #expect(press(53, "\u{1b}", command: true) == .cancel)
        #expect(press(51, "\u{7f}") == .clear)
        #expect(press(117, "\u{f728}") == .clear)
        #expect(press(18, "1") == .needsModifier)
        #expect(press(18, "1", shift: true) == .needsModifier)
        #expect(press(18, "1", command: true, control: true) == .combo(one))
        let labels: [(UInt32, String, String)] = [(96, "\u{f708}", "⌃⌥F5"), (49, " ", "⌃⌥Space"), (126, "\u{f700}", "⌃⌥↑"), (51, "\u{7f}", "⌃⌥⌫"), (10, "", "⌃⌥Key 10")]
        for (code, characters, shown) in labels {
            guard case .combo(let combo) = press(code, characters, option: true, control: true) else { Issue.record("\(shown) refused"); continue }
            #expect(combo.display == shown)
        }
    }

    @Test func refusesPlainCommandShortcuts() {
        func combo(_ code: UInt32, _ key: String, command: Bool = false, option: Bool = false, control: Bool = false, shift: Bool = false) -> KeyCombo {
            KeyCombo(keyCode: code, key: key, command: command, option: option, control: control, shift: shift)
        }
        #expect(!combo(8, "c", command: true).isAllowedAsGlobal)
        #expect(!combo(6, "z", command: true, shift: true).isAllowedAsGlobal)
        #expect(!combo(18, "1", control: true).isAllowedAsGlobal)
        #expect(!combo(18, "1", option: true).isAllowedAsGlobal)
        #expect(combo(18, "1", command: true, option: true).isAllowedAsGlobal)
        #expect(combo(18, "1", control: true, shift: true).isAllowedAsGlobal)
        #expect(combo(96, "F5", command: true).isAllowedAsGlobal)
        #expect(!combo(96, "F5").isAllowedAsGlobal)
        #expect(ShortcutInput(keyCode: 8, characters: "c", command: true, option: false, control: false, shift: false) == .tooCommon)
    }
}
