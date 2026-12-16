import CoreGraphics
import DispeekCore
import Foundation

extension DisplayState {
    var presets: [Preset] { settings.shownPresets(in: catalog) }
    var sizes: [LogicalSize] { settings.shownSizes(native: catalog.native, installed: hidpi) }

    @MainActor func isActive(_ preset: Preset) -> Bool {
        preset.isActive(in: catalog, brightness: brightness, contrast: contrast)
    }
}

extension AppModel {
    // All or nothing: without its mode, a preset changes nothing.
    func apply(_ preset: Preset, on id: CGDirectDisplayID) {
        guard let state = state(of: id) else { return }
        let display = state.display
        // Those are older than this one.
        pressed[id] = nil
        showPresetNotice(nil, on: display)
        guard !state.isActive(preset) else { return }
        guard case .success(let mode) = preset.resolve(in: state.catalog) else {
            let mode = (preset.sizeText(\.shown) ?? "") + (preset.rate.map { " at \($0)" } ?? "")
            return showPresetNotice("\"\(preset.name)\" needs \(mode), which \(display.name) doesn't offer right now.", on: display)
        }
        if let mode, !pick(mode, on: state) { return }
        brightness.apply(preset, on: id) { [weak self] skipped in
            let controls = skipped.map { "\($0)" }.joined(separator: " and ")
            self?.showPresetNotice("\"\(preset.name)\" skipped \(controls), which \(display.name) can't change right now.", on: display)
        }
    }

    // dispeek doesn't poll, so the sliders can be older than the monitor's own buttons: it's asked first.
    func shortcutPressed(_ owner: ShortcutOwner) {
        refresh()
        for state in displays where state.display.key == owner.display {
            guard let preset = state.presets.first(where: { $0.id == owner.preset }) else { continue }
            let id = state.id
            if pressed[id] != nil {
                pressed[id]?.append(preset)
            } else if preset.levels.isEmpty || state.ddc != .ok {
                apply(preset, on: id)
            } else {
                pressed[id] = [preset]
                brightness.read(id) { [weak self] in
                    self?.pressed.removeValue(forKey: id)?.forEach { self?.apply($0, on: id) }
                }
            }
        }
    }

    // The current size, brightness and contrast, asked first for the same reason.
    func addPreset(on id: CGDirectDisplayID, added: @escaping @MainActor (UUID) -> Void) {
        guard state(of: id)?.ddc == .ok else { return addPresetNow(on: id, added: added) }
        brightness.read(id) { [weak self] in self?.addPresetNow(on: id, added: added) }
    }

    private func addPresetNow(on id: CGDirectDisplayID, added: @MainActor (UUID) -> Void) {
        guard let state = state(of: id) else { return }
        let preset = Preset(name: state.presets.freeName, mode: state.catalog.current, brightness: state.brightness, contrast: state.contrast)
        editPresets(on: id) { $0.append(preset) }
        added(preset.id)
    }
}
