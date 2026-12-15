import CoreGraphics
import DispeekCore

extension DisplayState {
    var presets: [Preset] { settings.shownPresets(in: catalog) }

    @MainActor func isActive(_ preset: Preset) -> Bool {
        preset.isActive(in: catalog, brightness: brightness, contrast: contrast)
    }
}

extension AppModel {
    // All or nothing: without its mode, a preset changes nothing.
    func apply(_ preset: Preset, on id: CGDirectDisplayID) {
        guard let state = state(of: id), !state.isActive(preset) else { return }
        guard case .success(let mode) = preset.resolve(in: state.catalog) else {
            let mode = (preset.sizeText(\.shown) ?? "") + (preset.rate.map { " at \($0)" } ?? "")
            return show("\"\(preset.name)\" needs \(mode), which \(state.display.name) doesn't offer right now.", on: state)
        }
        if let mode, !pick(mode, on: state) { return }
        brightness.apply(preset, on: id)
    }
}
