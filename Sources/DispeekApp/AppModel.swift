import AppKit
import CoreGraphics
import DispeekCore
import Foundation
import Observation

struct DisplayState: Identifiable {
    let display: ExternalDisplay
    var catalog: ModeCatalog
    var settings: DisplaySettings
    var notice: String?
    var hidpi: OverrideState = .none
    var hidpiActive = false
    let controls: MonitorControls
    var id: CGDirectDisplayID { display.id }
    @MainActor var brightness: Double? { controls.brightness }
    @MainActor var contrast: Int? { controls.contrast }
    @MainActor var ddc: DDCStatus { controls.ddc }
}

@MainActor
@Observable
final class AppModel {
    private(set) var displays: [DisplayState] = []
    private(set) var countdown: (display: CGDirectDisplayID, countdown: RevertCountdown)? = nil
    private(set) var secondsLeft = 0
    private(set) var betterDisplayRunning = false
    private(set) var launchAtLogin = false
    private(set) var loginNotice: String?
    private(set) var overrideRunning = false
    private(set) var shortcutProblems: [ShortcutOwner: String] = [:]
    private(set) var brightnessKeys = false
    private(set) var keysNeedPermission = false

    @ObservationIgnored let ddc: DDCController
    @ObservationIgnored let brightness: BrightnessModel
    @ObservationIgnored private let store: SettingsStore
    @ObservationIgnored private var monitor: DisplayMonitor?
    @ObservationIgnored private var asleep = (mac: false, screens: false) {
        didSet { holdDDC() }
    }
    // Monitors don't answer during a mode switch.
    @ObservationIgnored private var switching = false {
        didSet { holdDDC() }
    }
    @ObservationIgnored private var loginRequested = false
    // Kept apart from `displays`, so a refresh doesn't drop them.
    @ObservationIgnored private var notices: [DisplayKey: String] = [:]
    @ObservationIgnored private var presetNotices: [DisplayKey: String] = [:]
    // Their HiDPI file changed, and it's only read when they connect.
    @ObservationIgnored private var replugs: Set<DisplayKey> = []
    @ObservationIgnored private var policies: [DisplayKey: RestorePolicy] = [:]
    // The target of dispeek's own last switch, so its callbacks aren't taken for a change made elsewhere.
    @ObservationIgnored private var expected: [DisplayKey: ModeChoice] = [:]
    @ObservationIgnored private var restoreChecks: [CGDirectDisplayID: Task<Void, Never>] = [:]
    @ObservationIgnored private var countdownTick: Task<Void, Never>?
    // Off while a new one is recorded, or the current ones couldn't be pressed for it.
    @ObservationIgnored var shortcutsPaused = false {
        didSet { updateShortcuts() }
    }
    // Presets from shortcuts, waiting for the monitor's current values.
    @ObservationIgnored var pressed: [CGDirectDisplayID: [Preset]] = [:]
    @ObservationIgnored private lazy var shortcuts = PresetShortcuts { [weak self] in self?.shortcutPressed($0) }
    @ObservationIgnored private lazy var panel = KeepOrRevertPanel(model: self)
    @ObservationIgnored private var keyTap: MediaKeyTap?
    @ObservationIgnored private var trustObserver: (any NSObjectProtocol)?
    @ObservationIgnored private lazy var hud = HUDPanel()

    init(safeMode: Bool = false, store: SettingsStore = SettingsStore()) {
        self.store = store
        ddc = DDCController(transport: { DDCChannel.channels(for: DisplaySystem.externalIDs())[$0] }, safeMode: safeMode)
        brightness = BrightnessModel(ddc: ddc, store: store)
    }

    func start() {
        let displays = DisplaySystem.externalDisplays()
        brightness.displaysChanged(displays, new: Set(displays.map(\.id)))
        refresh()
        let monitor = DisplayMonitor { [weak self] event in self?.handle(event) }
        monitor.start()
        self.monitor = monitor
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name(Dispeek.controlsChanged), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.brightness.readSoon() }
        }
        brightnessKeys = store.settings.brightnessKeys
        updateKeys()
    }

    // A display that just went away can still be listed.
    func refresh(without gone: CGDirectDisplayID? = nil) {
        let found = DisplaySystem.externalDisplays().filter { $0.id != gone }
        let settings = store.settings
        let keys = Set(found.map(\.key))
        notices = notices.filter { keys.contains($0.key) }
        presetNotices = presetNotices.filter { keys.contains($0.key) }
        replugs.formIntersection(keys)
        displays = found.map { display in
            let catalog = DisplaySystem.catalog(for: display.id)
            // Until the replug, the new file isn't in use even if older HiDPI sizes are.
            let active = catalog.hasHiDPIAboveHalf && !replugs.contains(display.key)
            return DisplayState(display: display, catalog: catalog, settings: settings[display.key], notice: notice(for: display),
                                hidpi: OverrideInstaller.state(of: display, store: store), hidpiActive: active,
                                controls: brightness.controls(for: display))
        }
        betterDisplayRunning = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "pro.betterdisplay.BetterDisplay" }
        updateShortcuts()
    }

    func popoverOpened() {
        refresh()
        // Whoever opens it is looking at a screen that's awake.
        asleep = (false, false)
        brightness.popoverOpened()
        refreshLogin()
    }

    func popoverClosed() {
        brightness.popoverClosed()
    }

    func select(_ option: SizeOption, on id: CGDirectDisplayID) {
        guard let state = state(of: id) else { return }
        pick(try? state.catalog.resolve(size: option.size, hidpi: option.hidpi, rate: nil).get(), on: state)
    }

    func select(rate: RefreshRate, on id: CGDirectDisplayID) {
        guard let state = state(of: id), let current = state.catalog.current else { return }
        pick(try? state.catalog.resolve(size: current.size, hidpi: current.isHiDPI, rate: rate).get(), on: state)
    }

    func setKeepMode(_ on: Bool, on id: CGDirectDisplayID) {
        guard let state = state(of: id) else { return }
        // A refresh rate the user hasn't kept yet isn't "this mode".
        let confirmed = pending(on: id)?.previous ?? state.catalog.current?.choice
        store.update(state.display.key) { settings in
            settings.keepMode = on
            if on, let confirmed { settings.savedMode = confirmed }
        }
        refresh()
    }

    func setShowAllSizes(_ on: Bool, on id: CGDirectDisplayID) {
        guard let state = state(of: id) else { return }
        store.update(state.display.key) { $0.showAllSizes = on }
        refresh()
    }

    func setKeepLevels(_ on: Bool, on id: CGDirectDisplayID) {
        guard let state = state(of: id) else { return }
        store.update(state.display.key) { $0.keepLevels = on }
        refresh()
    }

    // MARK: Brightness

    var builtIn: (id: CGDirectDisplayID, brightness: Float)? { brightness.builtIn }

    func setBrightness(_ value: Double, on id: CGDirectDisplayID) {
        brightness.setBrightness(value, on: id)
    }

    func settingsOpened() {
        brightness.readAll()
    }

    func setContrast(_ percent: Int, on id: CGDirectDisplayID) {
        brightness.setContrast(percent, on: id)
    }

    func setDragging(_ on: Bool, _ vcp: VCP, on id: CGDirectDisplayID) {
        brightness.setDragging(on, vcp, on: id)
    }

    func setBuiltInBrightness(_ value: Float) {
        brightness.setBuiltInBrightness(value)
    }

    func restoreGamma() {
        brightness.restoreGamma()
    }

    // MARK: Preset list and shortcuts

    func editPresets(on id: CGDirectDisplayID, _ change: (inout [Preset]) -> Void) {
        guard let state = state(of: id) else { return }
        let key = state.display.key
        let old = store.settings[key]
        var new = old
        new.editPresets(in: state.catalog, change)
        guard new != old else { return }
        // It may be about the preset that changed.
        presetNotices[key] = nil
        store.update(key) { $0 = new }
        refresh()
    }

    // Does nothing if another preset has it.
    func setShortcut(_ combo: KeyCombo?, for owner: ShortcutOwner) {
        guard combo.flatMap({ conflict($0, for: owner) }) == nil,
              let id = displays.first(where: { $0.display.key == owner.display })?.id else { return }
        editPresets(on: id) { $0.update(owner.preset) { $0.shortcut = combo } }
    }

    func conflict(_ combo: KeyCombo, for owner: ShortcutOwner) -> String? {
        shortcutPlan.conflict(combo, for: owner).map { takenMessage(by: $0, for: owner) }
    }

    private var shortcutPlan: ShortcutPlan { ShortcutPlan(displays.map { ($0.display.key, $0.presets) }) }

    private func updateShortcuts() {
        guard !shortcutsPaused else {
            _ = shortcuts.update([:])
            return
        }
        let plan = shortcutPlan
        var problems = plan.taken.reduce(into: [:]) { $0[$1.key] = takenMessage(by: $1.value, for: $1.key) }
        for owner in plan.refused { problems[owner] = "Needs a new shortcut: ⌃ or ⌥ plus another modifier." }
        for owner in shortcuts.update(plan.active) { problems[owner] = "Another app already uses this shortcut." }
        if problems != shortcutProblems { shortcutProblems = problems }
    }

    private func takenMessage(by other: ShortcutOwner, for owner: ShortcutOwner) -> String {
        let state = displays.first { $0.display.key == other.display }
        let name = state?.presets.first { $0.id == other.preset }?.name ?? ""
        let place = other.display == owner.display ? "" : " on \(state?.display.name ?? "another display")"
        return "\"\(name)\"\(place) already uses this shortcut."
    }

    // MARK: Welcome

    var welcomeShown: Bool { store.settings.welcomeShown }

    func markWelcomeShown() {
        if !welcomeShown { store.updateApp { $0.welcomeShown = true } }
    }

    var hiDPIOffer: DisplayState? {
        Welcome.hiDPIOffer(catalogs: displays.map(\.catalog), ours: displays.map(\.hidpiIsOurs)).map { displays[$0] }
    }

    // MARK: Brightness keys

    // Only turning them on asks for the permission.
    func setBrightnessKeys(_ on: Bool) {
        store.updateApp { $0.brightnessKeys = on }
        brightnessKeys = on
        updateKeys(prompt: on)
    }

    // The tap exists only while the keys are on and macOS lets dispeek see them.
    func updateKeys(prompt: Bool = false) {
        let allowed = brightnessKeys && MediaKeyTap.isTrusted(prompt: prompt)
        if allowed, keyTap == nil {
            let tap = MediaKeyTap { [weak self] in
                guard let self else { return .passThrough }
                return KeyRouting.target(enabled: brightnessKeys, pointerDisplay: DisplaySystem.displayUnderPointer(),
                                         answering: brightness.answering)
            } handle: { [weak self] press in
                self?.brightnessKeyPressed(press)
            } lost: { [weak self] in
                self?.keyTap = nil
                self?.updateKeys()
            }
            if tap.start() { keyTap = tap }
        } else if !allowed {
            keyTap?.stop()
            keyTap = nil
        }
        let missing = brightnessKeys && keyTap == nil
        if keysNeedPermission != missing { keysNeedPermission = missing }
        watchTrust(brightnessKeys)
    }

    // macOS posts this when the Accessibility list changes; the new answer takes a moment.
    private func watchTrust(_ on: Bool) {
        guard on != (trustObserver != nil) else { return }
        guard on else {
            trustObserver.map(DistributedNotificationCenter.default().removeObserver)
            trustObserver = nil
            return
        }
        trustObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(500))
                self?.updateKeys()
            }
        }
    }

    private func brightnessKeyPressed(_ press: MediaKeyTap.Press) {
        guard let value = brightness.step(up: press.key.up, fine: press.fine, on: press.display) else { return }
        hud.show(value, on: press.display)
    }

    // MARK: Launch at login

    func setLaunchAtLogin(_ on: Bool) {
        var failure: String?
        loginRequested = on
        do {
            try LoginItem.set(on)
        } catch {
            failure = "Couldn't turn \(on ? "on" : "off") launch at login: \(error.localizedDescription)"
        }
        refreshLogin(failure: failure)
    }

    func refreshLogin(failure: String? = nil) {
        let status = LoginItem.status
        launchAtLogin = status == .enabled
        // Turned off in System Settings later, it also says it needs approval, but nobody asked then.
        if launchAtLogin { loginRequested = false }
        loginNotice = status == .requiresApproval && loginRequested ? "Allow dispeek in System Settings → General → Login Items." : failure
    }

    // MARK: HiDPI override

    func installHiDPI(_ sizes: [LogicalSize]? = nil, on id: CGDirectDisplayID) {
        guard let state = state(of: id) else { return }
        runOverride(on: state.display) { () throws(OverrideFailure) in
            guard let native = state.catalog.native else { throw .noSizes }
            return try OverrideInstaller.prepareInstall(sizes ?? ModeCatalog.defaultFavorites(native: native), for: state.display, store: store)
        }
    }

    func removeHiDPI(on id: CGDirectDisplayID) {
        guard let state = state(of: id) else { return }
        runOverride(on: state.display) { () throws(OverrideFailure) in
            try OverrideInstaller.prepareRemove(for: state.display, store: store)
        }
    }

    private func runOverride(on display: ExternalDisplay, _ prepare: () throws(OverrideFailure) -> OverrideJob) {
        guard !overrideRunning else { return }
        let job: OverrideJob
        do throws(OverrideFailure) {
            job = try prepare()
        } catch {
            notices[display.key] = OverrideInstaller.message(for: error, display: display)
            refresh()
            return
        }
        overrideRunning = true
        Task {
            // The password prompt blocks until it's answered.
            let failure = await Task.detached { OverrideInstaller.runAsAdmin(job.shell) }.value
            overrideRunning = false
            do throws(OverrideFailure) {
                if let failure {
                    job.discard()
                    throw failure
                }
                try OverrideInstaller.finish(job, store: store)
                notices[display.key] = nil
                replugs.insert(display.key)
            } catch .cancelled {
            } catch {
                notices[display.key] = OverrideInstaller.message(for: error, display: display)
            }
            refresh()
        }
    }

    // MARK: Notices

    private func notice(for display: ExternalDisplay) -> String? {
        let replug = replugs.contains(display.key) ? "Unplug and replug \(display.name) (or restart) to apply." : nil
        let lines = [replug, notices[display.key], presetNotices[display.key]].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    // Nil once a preset worked.
    func showPresetNotice(_ notice: String?, on display: ExternalDisplay) {
        guard presetNotices[display.key] != notice else { return }
        presetNotices[display.key] = notice
        refresh()
    }

    // MARK: Keep or revert

    func keepPending() {
        guard let open = countdown else { return }
        endCountdown()
        if let key = state(of: open.display)?.display.key,
           DisplaySystem.catalog(for: open.display).current?.choice == open.countdown.proposed {
            store.update(key) { $0.savedMode = open.countdown.proposed }
        }
        refresh()
    }

    func revertPending() {
        guard let open = countdown else { return }
        endCountdown()
        guard let state = state(of: open.display) else { return }
        switchMode(of: state, to: state.catalog.mode(for: open.countdown.previous), save: true)
    }

    // A new refresh rate only counts once the user keeps it; until then the last confirmed mode stays saved.
    // Returns whether the display now runs the target.
    @discardableResult
    func pick(_ target: DisplayModeInfo?, on state: DisplayState) -> Bool {
        guard let target, let current = state.catalog.current?.choice else {
            return switchMode(of: state, to: target, save: true)
        }
        guard target.choice != current else { return true }
        let open = pending(on: state.id)
        let confirmed = open?.previous ?? current
        if target.choice == confirmed || (open == nil && !RevertCountdown.isNeeded(from: confirmed, to: target.choice)) {
            guard switchMode(of: state, to: target, save: true) else { return false }
            if open != nil { endCountdown() }
            return true
        }
        // One question at a time.
        if countdown != nil, open == nil { revertPending() }
        guard switchMode(of: state, to: target, save: false) else { return false }
        startCountdown(previous: confirmed, proposed: target.choice, on: state.id)
        return true
    }

    private func startCountdown(previous: ModeChoice, proposed: ModeChoice, on id: CGDirectDisplayID) {
        let started = RevertCountdown(previous: previous, proposed: proposed, startedAt: .now)
        countdown = (id, started)
        secondsLeft = started.secondsLeft(at: .now)
        countdownTick?.cancel()
        countdownTick = Task { [weak self] in
            while let deadline = self?.countdown?.countdown.deadline, !Task.isCancelled {
                // Wakes right after each whole second, so the number shown and the revert don't drift.
                let untilNext = deadline.timeIntervalSinceNow.truncatingRemainder(dividingBy: 1)
                try? await Task.sleep(for: .seconds(untilNext > 0.01 ? untilNext : 1))
                guard let self, !Task.isCancelled, let countdown = self.countdown?.countdown else { return }
                if countdown.isExpired(at: .now) {
                    self.revertPending()
                } else {
                    self.secondsLeft = countdown.secondsLeft(at: .now)
                }
            }
        }
        panel.show(on: id)
    }

    private func endCountdown() {
        countdownTick?.cancel()
        countdownTick = nil
        countdown = nil
        panel.close()
    }

    private func pending(on id: CGDirectDisplayID) -> RevertCountdown? {
        countdown?.display == id ? countdown?.countdown : nil
    }

    // MARK: Restore

    private func handle(_ event: DisplayEvent) {
        switch event {
        case .willSleep:
            asleep.mac = true
            return
        case .screensSlept:
            asleep.screens = true
            return
        case .woke: asleep.mac = false
        case .screensWoke: asleep.screens = false
        default: break
        }
        displaysChanged(event)
        var gone: CGDirectDisplayID?
        switch event {
        case .willSleep, .screensSlept, .mirroringChanged:
            break
        case .screensWoke:
            brightness.retryReads()
        case .connected(let id):
            pressed[id] = nil
            if countdown?.display == id { revertPending() }
            if let display = DisplaySystem.externalDisplays().first(where: { $0.id == id }) {
                replugs.remove(display.key)
                restoreSoon(display)
            }
        case .woke:
            if countdown != nil { revertPending() }
            for display in DisplaySystem.externalDisplays() { restoreSoon(display) }
        case .disconnected(let id):
            gone = id
            pressed[id] = nil
            if countdown?.display == id { endCountdown() }
            restoreChecks.removeValue(forKey: id)?.cancel()
        case .modeChanged(let id):
            modeChanged(on: id)
        }
        refresh(without: gone)
    }

    private func holdDDC() {
        ddc.setHeld(asleep.mac || asleep.screens || switching)
    }

    private func displaysChanged(_ event: DisplayEvent) {
        var displays = DisplaySystem.externalDisplays()
        var new: Set<CGDirectDisplayID> = []
        if case .connected(let id) = event { new = [id] }
        // It can still be listed.
        if case .disconnected(let id) = event { displays.removeAll { $0.id == id } }
        brightness.displaysChanged(displays, new: new)
    }

    // Events come in bursts: one check per display, and each new event restarts its wait.
    private func restoreSoon(_ display: ExternalDisplay) {
        policies[display.key, default: RestorePolicy()].connectedOrWoke(at: .now)
        restoreChecks[display.id]?.cancel()
        restoreChecks[display.id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.restore(display)
        }
    }

    private func restore(_ display: ExternalDisplay) {
        restoreChecks[display.id] = nil
        refresh()
        // Gone again after a slow wake: its own connect event follows. An open question decides for itself.
        guard let state = state(of: display.id), state.display.key == display.key, pending(on: display.id) == nil else { return }
        let key = display.key
        switch policies[key, default: RestorePolicy()].afterSettle(saved: state.settings.savedMode, keepMode: state.settings.keepMode,
                                                                    catalog: state.catalog, at: .now) {
        case .none, .adopt:
            notices[key] = nil
        case .switchTo(let mode):
            switchMode(of: state, to: mode, save: false)
        case .unavailable(let choice):
            let hint = choice.hidpi ? " If HiDPI isn't set up for this monitor yet, set it up and replug." : ""
            notices[key] = "\(choice.size.shown)\(choice.hidpi ? " HiDPI" : "") at \(choice.rate) isn't available right now.\(hint)"
        case .paused:
            notices[key] = "Stopped restoring: something else keeps changing this display."
        }
        refresh()
    }

    // A mode changed elsewhere becomes the saved one.
    private func modeChanged(on id: CGDirectDisplayID) {
        guard let display = state(of: id)?.display, let current = DisplaySystem.catalog(for: id).current?.choice else { return }
        let key = display.key
        let ours = expected[key]
        if current != ours {
            // One switch can report more than once, so it's forgotten only once another mode shows up.
            expected[key] = nil
            // Changed elsewhere while the question is open: drop it rather than revert over that choice.
            if let open = pending(on: id), current != open.proposed { endCountdown() }
        }
        guard pending(on: id) == nil else { return }
        let settings = store.settings[key]
        switch policies[key, default: RestorePolicy()].modeChanged(
            saved: settings.savedMode, keepMode: settings.keepMode, current: current, expected: ours, at: .now) {
        case .adopt(let choice):
            store.update(key) { $0.savedMode = choice }
        case .none where settings.keepMode && settings.savedMode != nil && current != settings.savedMode && current != ours:
            // macOS reset it late, inside the guard after a connect or wake: check again once it settles.
            restoreSoon(display)
        default:
            break
        }
    }

    // MARK: Switching

    // Every switch dispeek makes goes through here. Returns whether the display now runs the target.
    @discardableResult
    private func switchMode(of state: DisplayState, to target: DisplayModeInfo?, save: Bool) -> Bool {
        let key = state.display.key
        guard let target else {
            notices[key] = DisplayError.modeNotFound.message(for: state.display)
            refresh()
            return false
        }
        guard target.choice != state.catalog.current?.choice else { return true }
        defer { refresh() }
        // Set first: the display's callback can arrive during the switch.
        expected[key] = target.choice
        switching = true
        defer { switching = false }
        do {
            try DisplaySystem.apply(target, to: state.id)
        } catch {
            expected[key] = nil
            notices[key] = error.message(for: state.display)
            return false
        }
        // Like the CLI: only a mode the display really took counts.
        guard DisplaySystem.catalog(for: state.id).current?.choice == target.choice else {
            expected[key] = nil
            notices[key] = "\(state.display.name) didn't switch to that mode."
            return false
        }
        if save { store.update(key) { $0.savedMode = target.choice } }
        notices[key] = nil
        presetNotices[key] = nil
        return true
    }

    func state(of id: CGDirectDisplayID) -> DisplayState? {
        displays.first { $0.id == id }
    }

    #if DEBUG
    func loadSample(countdown seconds: Int? = nil, foreign: Bool = false, ddc: Bool = true, external: Bool = true,
                    presets: [Preset]? = nil, problems: [UUID: String] = [:], notice: String? = nil,
                    keysNeedPermission: Bool = false, hidpiMissing: Bool = false) {
        brightnessKeys = keysNeedPermission
        self.keysNeedPermission = keysNeedPermission
        guard external else { return brightness.loadSample(nil, answers: false) }
        var modes: [DisplayModeInfo] = []
        func add(_ width: Int, _ height: Int, hidpi: Bool, native: Bool = false) {
            for hz in [144.0, 120, 100, 60] {
                let scale = hidpi ? 2 : 1
                modes.append(DisplayModeInfo(id: Int32(modes.count + 1), width: width, height: height,
                                             pixelWidth: width * scale, pixelHeight: height * scale, refreshRate: hz,
                                             ioFlags: native ? 0x0200_0000 : 0, usableForDesktopGUI: true))
            }
        }
        add(2560, 1440, hidpi: false, native: true)
        for (width, height) in hidpiMissing ? [] : [(1600, 900), (1920, 1080), (2048, 1152), (2304, 1296)] {
            add(width, height, hidpi: true)
        }
        let catalog = ModeCatalog(modes: modes, currentID: modes.first { $0.width == 1920 && $0.refreshRate == 144 }?.id)
        var settings = DisplaySettings()
        settings.savedMode = catalog.current?.choice
        settings.presets = presets
        let display = ExternalDisplay(id: 9_999, key: DisplayKey(vendor: 0x5a63, model: 0x3041, serial: 0x1010101),
                                      name: "VX2756-2K-PRO")
        brightness.loadSample(display, answers: ddc)
        let sizes = [LogicalSize(1920, 1080), LogicalSize(2048, 1152)]
        displays = [DisplayState(display: display, catalog: catalog, settings: settings, notice: notice,
                                 hidpi: foreign ? .foreign(sizes) : hidpiMissing ? .none : .ours(sizes), hidpiActive: true,
                                 controls: brightness.controls(for: display))]
        shortcutProblems = problems.reduce(into: [:]) { $0[ShortcutOwner(display: display.key, preset: $1.key)] = $1.value }
        betterDisplayRunning = foreign || hidpiMissing
        if let seconds, let current = catalog.current {
            let proposed = ModeChoice(size: current.size, hidpi: current.isHiDPI, rate: RefreshRate(hz: 120))
            countdown = (display.id, RevertCountdown(previous: current.choice, proposed: proposed, startedAt: .now))
            secondsLeft = seconds
        }
    }
    #endif
}
