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
    fileprivate(set) var brightnessUnsupported = false

    @ObservationIgnored fileprivate let key: DisplayKey
    // The monitor's own value, as last read or sent; brightness at its floor is stored as 0.
    @ObservationIgnored fileprivate var levels: [VCP: (raw: Int, max: Int)] = [:]
    @ObservationIgnored fileprivate var answered: [VCP: Bool] = [:]
    @ObservationIgnored fileprivate var moves: [VCP: Int] = [:]
    @ObservationIgnored fileprivate var brightnessWrites = 0
    // Counted, so one that waits for an answer doesn't undo a newer one.
    @ObservationIgnored fileprivate var presets = 0
    @ObservationIgnored fileprivate var dragging: Set<VCP> = []
    // A read came in during a drag, so another one follows it.
    @ObservationIgnored fileprivate var readMissed = false
    // Only with the backlight at 0 and a slider to undo it; a new monitor gets the benefit of the doubt.
    @ObservationIgnored fileprivate var canDim: Bool
    // Raw brightness up to here counts as 0: the monitor doesn't go lower.
    @ObservationIgnored fileprivate var floor: Int
    @ObservationIgnored fileprivate var findingFloor = false
    // The first answer after a connect gets the saved value back.
    @ObservationIgnored fileprivate var restoring: Set<VCP> = [.brightness, .contrast]

    fileprivate init(key: DisplayKey, floor: Int, safeMode: Bool) {
        self.key = key
        self.floor = floor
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
    @ObservationIgnored private var rereading: Task<Void, Never>?
    @ObservationIgnored private var builtInWrites: Task<Void, Never>?

    init(ddc: DDCController, store: SettingsStore) {
        self.ddc = ddc
        self.store = store
    }

    func controls(for display: ExternalDisplay) -> MonitorControls {
        if let known = monitors[display.id], known.key == display.key { return known }
        let controls = MonitorControls(key: display.key, floor: store.settings[display.key].backlightFloor ?? 0, safeMode: ddc.safeMode)
        monitors[display.id] = controls
        return controls
    }

    // MARK: Display events

    // `new` are the ones that just connected.
    func displaysChanged(_ displays: [ExternalDisplay], new: Set<CGDirectDisplayID> = []) {
        ddc.displaysChanged(Set(displays.map(\.id)))
        for id in monitors.keys where new.contains(id) || !displays.contains(where: { $0.id == id }) {
            monitors[id].map(endDrags)
            monitors[id] = nil
        }
        for display in displays {
            _ = controls(for: display)
            if new.contains(display.id) { read(display.id) }
        }
        redim(settled: false)
        redimSoon()
    }

    // Some monitors take longer to wake up than the first read waits.
    func retryReads() {
        for (id, controls) in monitors where controls.answered[.brightness] == false { read(id) }
    }

    // At most one read every 200 ms, and always one after the last change.
    func readSoon() {
        guard rereading == nil else { return }
        rereading = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard let self else { return }
            rereading = nil
            monitors.keys.forEach { self.read($0) }
        }
    }

    func readAll() {
        monitors.keys.forEach { read($0) }
    }

    func popoverOpened() {
        monitors.keys.forEach { read($0) }
        // While a write is pending, the display's value is older than the slider's.
        guard builtInWrites == nil else { return }
        builtIn = DisplaySystem.builtInID().flatMap { id in PrivateDisplay.builtInBrightness(id).map { (id, $0) } }
    }

    // Its sliders are gone before they can report the end of a drag.
    func popoverClosed() {
        monitors.values.forEach(endDrags)
    }

    func restoreGamma() {
        settling?.cancel()
        monitors.values.forEach(endDrags)
        // Nothing may dim them again after this.
        monitors = [:]
        dimmer.restoreAll()
    }

    // MARK: Reading

    // `done` runs after the last answer, also if the display is gone by then.
    func read(_ id: CGDirectDisplayID, done: (@MainActor () -> Void)? = nil) {
        guard !ddc.safeMode, let controls = monitors[id] else { done?(); return }
        controls.readMissed = !controls.dragging.isEmpty
        let free = [VCP.brightness, .contrast].filter { !controls.dragging.contains($0) }
        if free.isEmpty { done?() }
        var waiting = free.count
        for vcp in free {
            let moves = controls.moves[vcp]
            ddc.read(vcp, on: id) { [weak self, weak controls] reply in
                waiting -= 1
                defer { if waiting == 0 { done?() } }
                guard let self, let controls, monitors[id] === controls else { return }
                if controls.dragging.contains(vcp) { controls.readMissed = true }
                // The user's newer position wins over an older answer.
                guard controls.moves[vcp] == moves, !controls.dragging.contains(vcp),
                      vcp != .brightness || !controls.findingFloor else { return }
                received(reply, vcp, controls, id)
            }
        }
    }

    private func received(_ reply: DDCReply, _ vcp: VCP, _ controls: MonitorControls, _ id: CGDirectDisplayID) {
        let old = controls.levels[vcp]
        let floor = vcp == .brightness ? controls.floor : 0
        controls.levels[vcp] = if case .value(let current, let max) = reply { (current <= floor ? 0 : current, max) } else { nil }
        controls.answered[vcp] = reply != .invalid
        controls.ddc = controls.answered.values.contains(true) ? .ok : controls.answered.count == 2 ? .noReply : .unknown
        if case .value(_, let max) = reply { restoreOrRemember(vcp, controls, id, max: max) }
        if reply == .unsupported { controls.restoring.remove(vcp) }
        let level = controls.levels[vcp]
        // A level that didn't change keeps the slider where the user left it, without rounding.
        let unchanged = level != nil && old?.raw == level?.raw && old?.max == level?.max
        switch vcp {
        case .contrast:
            if !unchanged { controls.contrast = level.map { DDCPacket.percent($0.raw, max: $0.max) } }
        case .brightness:
            controls.brightnessUnsupported = reply == .unsupported
            controls.canDim = level?.raw == 0
            // Raised on the monitor itself, so the dimming has to go.
            if let level, level.raw > 0 { saveDim(nil, controls.key) }
            if !unchanged {
                controls.brightness = level.map {
                    CombinedBrightness.slider(backlightPercent: DDCPacket.percent($0.raw, max: $0.max), dim: store.settings[controls.key].softwareDim ?? 1)
                }
            }
            dimmer.recapture(id)
            dim(id, controls)
        }
    }

    // Some monitors forget values set over DDC when replugged. Later answers are changes made on the monitor.
    private func restoreOrRemember(_ vcp: VCP, _ controls: MonitorControls, _ id: CGDirectDisplayID, max: Int) {
        guard let raw = controls.levels[vcp]?.raw else { return }
        if controls.restoring.remove(vcp) != nil, let saved = store.settings[controls.key].levelToRestore(vcp, current: raw, max: max) {
            controls.levels[vcp]?.raw = saved
            ddc.set(vcp, raw: saved, on: id)
        } else {
            remember(vcp, controls)
        }
    }

    private func remember(_ vcp: VCP, _ controls: MonitorControls) {
        guard !controls.dragging.contains(vcp), let raw = controls.levels[vcp]?.raw, store.settings[controls.key].saved(vcp) != raw else { return }
        store.update(controls.key) { $0.save(vcp, raw: raw) }
    }

    // MARK: Monitor sliders

    func setDragging(_ on: Bool, _ vcp: VCP, on id: CGDirectDisplayID) {
        guard let controls = monitors[id] else { return }
        if on {
            controls.dragging.insert(vcp)
            // The color profile can have changed since it was dimmed.
            if vcp == .brightness { dimmer.recapture(id) }
        } else {
            endDrag(controls, vcp)
        }
    }

    private func endDrag(_ controls: MonitorControls, _ vcp: VCP) {
        guard controls.dragging.remove(vcp) != nil else { return }
        remember(vcp, controls)
        if vcp == .brightness, let brightness = controls.brightness { saveDim(slider: brightness, controls.key) }
        if controls.readMissed, controls.dragging.isEmpty { readSoon() }
    }

    private func endDrags(_ controls: MonitorControls) {
        controls.dragging.forEach { endDrag(controls, $0) }
    }

    // DDC waits by itself while a mode switch settles. `skipped` gets what the monitor can't do, if anything.
    func apply(_ preset: Preset, on id: CGDirectDisplayID, skipped: @escaping @MainActor ([VCP]) -> Void) {
        let levels = preset.levels
        guard !levels.isEmpty, let controls = monitors[id] else { return }
        controls.presets += 1
        guard ddc.safeMode || levels.allSatisfy({ controls.answered[$0.vcp] != nil }) else {
            let number = controls.presets
            return read(id) { [weak self, weak controls] in
                guard let self, let controls, monitors[id] === controls, controls.presets == number else { return }
                apply(preset, on: id, skipped: skipped)
            }
        }
        for (vcp, percent) in levels where controls.levels[vcp] != nil { move(vcp, to: percent, on: id) }
        let missing = levels.map(\.vcp).filter { controls.levels[$0] == nil }
        if !missing.isEmpty { skipped(missing) }
    }

    private func move(_ vcp: VCP, to percent: Int, on id: CGDirectDisplayID) {
        switch vcp {
        case .brightness:
            // Like at the start of a drag: the color profile can have changed.
            dimmer.recapture(id)
            setBrightness(Double(percent), on: id)
        case .contrast:
            setContrast(percent, on: id)
        }
    }

    // External displays whose brightness is known, so a key can move it.
    var answering: Set<CGDirectDisplayID> {
        Set(monitors.filter { $0.value.brightness != nil && $0.value.levels[.brightness] != nil }.keys)
    }

    // One brightness key press. Returns the new value, nil if the monitor's isn't known.
    func step(up: Bool, fine: Bool, on id: CGDirectDisplayID) -> Double? {
        guard let controls = monitors[id], let current = controls.brightness, controls.levels[.brightness] != nil else { return nil }
        // Like at the start of a drag: the color profile can have changed.
        dimmer.recapture(id)
        setBrightness(BrightnessStep.next(current, up: up, fine: fine), on: id)
        return controls.brightness
    }

    func setContrast(_ percent: Int, on id: CGDirectDisplayID) {
        guard let controls = monitors[id], let level = controls.levels[.contrast] else { return }
        let percent = min(max(percent, 0), 100)
        controls.moves[.contrast, default: 0] += 1
        controls.contrast = percent
        let raw = DDCPacket.raw(percent, max: level.max)
        controls.restoring.remove(.contrast)
        guard raw != level.raw else { return }
        controls.levels[.contrast]?.raw = raw
        remember(.contrast, controls)
        ddc.set(.contrast, raw: raw, on: id)
    }

    // Going down, the dimming waits until the backlight is at 0; going up, it's gone before the backlight rises.
    func setBrightness(_ value: Double, on id: CGDirectDisplayID) {
        guard value.isFinite, let controls = monitors[id], let level = controls.levels[.brightness] else { return }
        let value = min(max(value, 0), 100)
        controls.moves[.brightness, default: 0] += 1
        controls.brightness = value
        if !controls.dragging.contains(.brightness) { saveDim(slider: value, controls.key) }
        dim(id, controls)
        var raw = CombinedBrightness(slider: value).raw(max: level.max)
        if raw <= controls.floor { raw = 0 }
        controls.restoring.remove(.brightness)
        guard raw != level.raw else { return }
        controls.levels[.brightness]?.raw = raw
        remember(.brightness, controls)
        controls.canDim = false
        controls.brightnessWrites += 1
        let write = controls.brightnessWrites
        guard raw == 0 else { return ddc.set(.brightness, raw: raw, on: id) }
        ddc.set(.brightness, raw: 0, on: id) { [weak self, weak controls] in
            // An older 0 that was replaced also reports here, while the backlight can still be up.
            guard let self, let controls, monitors[id] === controls, controls.levels[.brightness]?.raw == 0,
                  controls.brightnessWrites == write else { return }
            controls.canDim = true
            dim(id, controls)
            findFloor(id, controls)
        }
    }

    // Some monitors stop above 0. Two equal answers, so a fade isn't taken for the floor.
    private func findFloor(_ id: CGDirectDisplayID, _ controls: MonitorControls, last: Int? = nil, tries: Int = 5) {
        controls.findingFloor = true
        ddc.read(.brightness, on: id) { [weak self, weak controls] reply in
            guard let controls else { return }
            controls.findingFloor = false
            guard let self, monitors[id] === controls, controls.levels[.brightness]?.raw == 0,
                  case .value(let current, let max) = reply else { return }
            guard current == 0 || current == last else {
                if tries > 1 { findFloor(id, controls, last: current, tries: tries - 1) }
                return
            }
            // Far above 0 it ignored the write instead.
            guard current * 4 <= max else { return }
            controls.floor = controls.floor == 0 ? current : min(controls.floor, current)
            let floor = controls.floor == 0 ? nil : controls.floor
            if store.settings[controls.key].backlightFloor != floor { store.update(controls.key) { $0.backlightFloor = floor } }
        }
    }

    private func saveDim(slider: Double, _ key: DisplayKey) {
        let dim = CombinedBrightness(slider: slider).dim
        saveDim(dim < 1 ? dim : nil, key)
    }

    private func saveDim(_ dim: Double?, _ key: DisplayKey) {
        guard store.settings[key].softwareDim != dim else { return }
        store.update(key) { $0.softwareDim = dim }
    }

    // MARK: Dimming

    private func wantedDim(_ controls: MonitorControls) -> Double {
        guard controls.canDim else { return 1 }
        return controls.brightness.map { CombinedBrightness(slider: $0).dim } ?? store.settings[controls.key].softwareDim ?? 1
    }

    private func dim(_ id: CGDirectDisplayID, _ controls: MonitorControls) {
        if !dimmer.apply(wantedDim(controls), to: id) { redimSoon() }
    }

    private func redim(settled: Bool) {
        dimmer.apply(monitors.mapValues(wantedDim), settled: settled)
    }

    // macOS can reset gamma again while the displays settle, and a failed change gets one more try.
    private func redimSoon() {
        settling?.cancel()
        settling = Task { [weak self] in
            try? await Task.sleep(for: .seconds(DDCController.settleTime))
            if !Task.isCancelled { self?.redim(settled: true) }
        }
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
