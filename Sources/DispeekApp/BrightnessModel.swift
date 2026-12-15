import CoreGraphics
import DispeekCore
import Foundation
import Observation

enum DDCStatus {
    case unknown, ok, noReply, off
}

// What the sliders of one connected monitor show. A reconnect starts a new one, so late answers can't reach it.
@MainActor
@Observable
final class MonitorControls {
    fileprivate(set) var ddc = DDCStatus.unknown
    // Slider positions, 0…100. Nil until the monitor answers, and then nothing is written either.
    fileprivate(set) var brightness: Double?
    fileprivate(set) var contrast: Int?

    @ObservationIgnored fileprivate let key: DisplayKey
    // The monitor's own value, as last read or sent.
    @ObservationIgnored fileprivate var levels: [VCP: (raw: Int, max: Int)] = [:]
    @ObservationIgnored fileprivate var answered: [VCP: Bool] = [:]
    @ObservationIgnored fileprivate var moves: [VCP: Int] = [:]
    @ObservationIgnored fileprivate var dragging: Set<VCP> = []
    // Only with the backlight at 0 and a slider to undo it; a new monitor gets the benefit of the doubt.
    @ObservationIgnored fileprivate var canDim: Bool

    fileprivate init(key: DisplayKey, safeMode: Bool) {
        self.key = key
        canDim = !safeMode
        if safeMode { ddc = .off }
    }
}

@MainActor
@Observable
final class BrightnessModel {
    private(set) var builtIn: (id: CGDirectDisplayID, brightness: Float)?

    @ObservationIgnored private let ddc: DDCController
    @ObservationIgnored private let store: SettingsStore
    @ObservationIgnored private let dimmer = GammaDimmer()
    @ObservationIgnored private var monitors: [CGDirectDisplayID: MonitorControls] = [:]
    @ObservationIgnored private var settling: Task<Void, Never>?
    @ObservationIgnored private var builtInWrites: Task<Void, Never>?

    init(ddc: DDCController, store: SettingsStore) {
        self.ddc = ddc
        self.store = store
    }

    func controls(for display: ExternalDisplay) -> MonitorControls {
        if let known = monitors[display.id], known.key == display.key { return known }
        let controls = MonitorControls(key: display.key, safeMode: ddc.safeMode)
        monitors[display.id] = controls
        return controls
    }

    // MARK: Display events

    // `new` are the ones that just connected.
    func displaysChanged(_ displays: [ExternalDisplay], new: Set<CGDirectDisplayID> = []) {
        ddc.displaysChanged(Set(displays.map(\.id)))
        for id in monitors.keys where new.contains(id) || !displays.contains(where: { $0.id == id }) {
            monitors[id] = nil
        }
        for display in displays {
            _ = controls(for: display)
            if new.contains(display.id) { read(display.id) }
        }
        redim()
        // macOS can reset gamma again while the displays settle.
        settling?.cancel()
        settling = Task { [weak self] in
            try? await Task.sleep(for: .seconds(DDCController.settleTime))
            if !Task.isCancelled { self?.redim() }
        }
    }

    func popoverOpened() {
        for (id, controls) in monitors {
            // A drag the last popover closed on never ended.
            controls.dragging = []
            read(id)
        }
        // While a write is pending, the display's value is older than the slider's.
        guard builtInWrites == nil else { return }
        builtIn = DisplaySystem.builtInID().flatMap { id in PrivateDisplay.builtInBrightness(id).map { (id, $0) } }
    }

    func restoreGamma() {
        settling?.cancel()
        // Nothing may dim them again after this.
        monitors = [:]
        dimmer.restoreAll()
    }

    // MARK: Reading

    private func read(_ id: CGDirectDisplayID) {
        guard !ddc.safeMode, let controls = monitors[id] else { return }
        for vcp in [VCP.brightness, .contrast] {
            let moves = controls.moves[vcp]
            ddc.read(vcp, on: id) { [weak self, weak controls] reply in
                // The user's newer position wins over an older answer.
                guard let self, let controls, monitors[id] === controls,
                      controls.moves[vcp] == moves, !controls.dragging.contains(vcp) else { return }
                received(reply, vcp, controls, id)
            }
        }
    }

    private func received(_ reply: DDCReply, _ vcp: VCP, _ controls: MonitorControls, _ id: CGDirectDisplayID) {
        let old = controls.levels[vcp]
        controls.levels[vcp] = if case .value(let current, let max) = reply { (current, max) } else { nil }
        controls.answered[vcp] = reply != .invalid
        controls.ddc = controls.answered.values.contains(true) ? .ok : controls.answered.count == 2 ? .noReply : .unknown
        let level = controls.levels[vcp]
        // A level that didn't change keeps the slider where the user left it, without rounding.
        let unchanged = level != nil && old?.raw == level?.raw && old?.max == level?.max
        switch vcp {
        case .contrast:
            if !unchanged { controls.contrast = level.map { DDCPacket.percent($0.raw, max: $0.max) } }
        case .brightness:
            controls.canDim = level?.raw == 0
            // Raised on the monitor itself, so the dimming has to go.
            if let level, level.raw > 0 { saveDim(nil, controls.key) }
            if !unchanged {
                controls.brightness = level.map {
                    CombinedBrightness.slider(backlightPercent: DDCPacket.percent($0.raw, max: $0.max), dim: store.settings[controls.key].softwareDim ?? 1)
                }
            }
            dimmer.recapture(id)
            dimmer.apply(controls.canDim ? store.settings[controls.key].softwareDim ?? 1 : 1, to: id)
        }
    }

    // MARK: Monitor sliders

    func setDragging(_ on: Bool, _ vcp: VCP, on id: CGDirectDisplayID) {
        if on { monitors[id]?.dragging.insert(vcp) } else { monitors[id]?.dragging.remove(vcp) }
    }

    func setContrast(_ percent: Int, on id: CGDirectDisplayID) {
        guard let controls = monitors[id], let level = controls.levels[.contrast] else { return }
        let percent = min(max(percent, 0), 100)
        controls.moves[.contrast, default: 0] += 1
        controls.contrast = percent
        let raw = DDCPacket.raw(percent, max: level.max)
        guard raw != level.raw else { return }
        controls.levels[.contrast]?.raw = raw
        ddc.set(.contrast, raw: raw, on: id)
    }

    // Going down, the dimming waits until the backlight is at 0; going up, it's gone before the backlight rises.
    func setBrightness(_ value: Double, on id: CGDirectDisplayID) {
        guard value.isFinite, let controls = monitors[id], let level = controls.levels[.brightness] else { return }
        let value = min(max(value, 0), 100)
        controls.moves[.brightness, default: 0] += 1
        controls.brightness = value
        let target = CombinedBrightness(slider: value)
        saveDim(target.dim < 1 ? target.dim : nil, controls.key)
        if target.dim == 1 || controls.canDim { dimmer.apply(target.dim, to: id) }
        let raw = Int((target.backlight * Double(level.max)).rounded())
        guard raw != level.raw else { return }
        controls.levels[.brightness]?.raw = raw
        controls.canDim = false
        guard raw == 0 else { return ddc.set(.brightness, raw: raw, on: id) }
        ddc.set(.brightness, raw: 0, on: id) { [weak self, weak controls] in
            guard let self, let controls, monitors[id] === controls, controls.levels[.brightness]?.raw == 0 else { return }
            controls.canDim = true
            redim(id, controls)
        }
    }

    private func saveDim(_ dim: Double?, _ key: DisplayKey) {
        guard store.settings[key].softwareDim != dim else { return }
        store.update(key) { $0.softwareDim = dim }
    }

    private func redim() {
        for (id, controls) in monitors where controls.canDim { redim(id, controls) }
    }

    private func redim(_ id: CGDirectDisplayID, _ controls: MonitorControls) {
        guard let dim = store.settings[controls.key].softwareDim else { return }
        dimmer.recapture(id)
        dimmer.apply(dim, to: id)
    }

    // MARK: Built-in display

    // Written at once and then at most every 50 ms, always ending on the newest value.
    func setBuiltInBrightness(_ value: Float) {
        guard value.isFinite, builtIn != nil else { return }
        builtIn?.brightness = min(max(value, 0), 1)
        guard builtInWrites == nil else { return }
        builtInWrites = Task { [weak self] in
            var sent: Float?
            while let self, let (id, brightness) = builtIn, brightness != sent {
                _ = PrivateDisplay.setBuiltInBrightness(id, brightness)
                sent = brightness
                try? await Task.sleep(for: .milliseconds(50))
            }
            self?.builtInWrites = nil
        }
    }

    #if DEBUG
    func loadSample(_ display: ExternalDisplay?, answers: Bool) {
        builtIn = (1, 0.8)
        guard let controls = display.map(controls) else { return }
        controls.ddc = answers ? .ok : .noReply
        controls.brightness = answers ? 62 : nil
        controls.contrast = answers ? 70 : nil
    }
    #endif
}
