import AppKit
import DispeekCore
import Observation

// One for the whole window, so only one shortcut is recorded at a time.
@MainActor
@Observable
final class ShortcutRecorder {
    private(set) var owner: ShortcutOwner?
    private(set) var hint: String?
    // The last recorded one, if another preset has it.
    private(set) var refused: (owner: ShortcutOwner, combo: KeyCombo)?

    @ObservationIgnored private let model: AppModel
    @ObservationIgnored private var monitor: Any?

    init(model: AppModel) {
        self.model = model
    }

    func start(_ owner: ShortcutOwner) {
        stop()
        refused = nil
        self.owner = owner
        model.shortcutsPaused = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.record(event, for: owner) }
            return nil
        }
    }

    func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        owner = nil
        hint = nil
        model.shortcutsPaused = false
    }

    func clear(_ owner: ShortcutOwner) {
        refused = nil
        model.setShortcut(nil, for: owner)
    }

    private func record(_ event: NSEvent, for owner: ShortcutOwner) {
        let flags = event.modifierFlags
        switch ShortcutInput(keyCode: UInt32(event.keyCode), characters: event.characters(byApplyingModifiers: []) ?? "",
                             command: flags.contains(.command), option: flags.contains(.option),
                             control: flags.contains(.control), shift: flags.contains(.shift)) {
        case .cancel:
            stop()
        case .needsModifier:
            hint = "Add ⌘, ⌥ or ⌃"
        case .clear:
            stop()
            clear(owner)
        case .combo(let combo):
            stop()
            if model.conflict(combo, for: owner) != nil { refused = (owner, combo) }
            model.setShortcut(combo, for: owner)
        }
    }
}
