import Carbon
import DispeekCore

// A system-wide shortcut through Carbon, which needs no Accessibility permission.
@MainActor
final class HotKey {
    private static var actions: [UInt32: @MainActor () -> Void] = [:]
    private static var lastID: UInt32 = 0
    private static var listening = false

    private let id: UInt32
    private let ref: EventHotKeyRef

    // Nil if another app or macOS already uses the combination.
    init?(_ combo: KeyCombo, action: @escaping @MainActor () -> Void) {
        guard !Self.isUsedByMacOS(combo) else { return nil }
        Self.listen()
        Self.lastID += 1
        var ref: EventHotKeyRef?
        // Without "exclusive", Carbon doesn't report that another app has it.
        guard RegisterEventHotKey(combo.keyCode, combo.carbonModifiers, EventHotKeyID(signature: 0x4453_504B, id: Self.lastID),
                                  GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref) == noErr, let ref else { return nil }
        id = Self.lastID
        self.ref = ref
        Self.actions[id] = action
    }

    func remove() {
        UnregisterEventHotKey(ref)
        Self.actions[id] = nil
    }

    private static func listen() {
        guard !listening else { return }
        listening = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var pressed = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                    MemoryLayout<EventHotKeyID>.size, nil, &pressed) == noErr else { return OSStatus(eventNotHandledErr) }
            let id = pressed.id
            DispatchQueue.main.async { MainActor.assumeIsolated { HotKey.actions[id]?() } }
            return noErr
        }, 1, &spec, nil, nil)
    }

    private static func isUsedByMacOS(_ combo: KeyCombo) -> Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let keys = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        // macOS lists arrows and F keys with the fn flag.
        let fn = combo.keyCode >= 96 ? 0x20000 : 0
        return keys.contains { key in
            key[kHISymbolicHotKeyEnabled] as? Bool == true && key[kHISymbolicHotKeyCode] as? Int == Int(combo.keyCode)
                && (key[kHISymbolicHotKeyModifiers] as? Int).map { $0 | fn } == Int(combo.carbonModifiers) | fn
        }
    }
}
