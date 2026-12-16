import DispeekCore

// Keeps the registered hot keys in step with the presets of the connected displays.
@MainActor
final class PresetShortcuts {
    private let pressed: @MainActor (ShortcutOwner) -> Void
    private var registered: [ShortcutOwner: (combo: KeyCombo, key: HotKey)] = [:]

    init(pressed: @escaping @MainActor (ShortcutOwner) -> Void) {
        self.pressed = pressed
    }

    // Returns the ones that are taken. The next update tries those again.
    func update(_ wanted: [ShortcutOwner: KeyCombo]) -> Set<ShortcutOwner> {
        // All removals first, so two presets can swap.
        for (owner, entry) in registered where wanted[owner] != entry.combo {
            entry.key.remove()
            registered[owner] = nil
        }
        var failed: Set<ShortcutOwner> = []
        for (owner, combo) in wanted where registered[owner] == nil {
            if let key = HotKey(combo, action: { [weak self] in self?.pressed(owner) }) {
                registered[owner] = (combo, key)
            } else {
                failed.insert(owner)
            }
        }
        return failed
    }
}
