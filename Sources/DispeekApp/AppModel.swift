import CoreGraphics
import DispeekCore
import Observation

struct DisplayState: Identifiable {
    let display: ExternalDisplay
    var catalog: ModeCatalog
    var settings: DisplaySettings
    var notice: String?
    var id: CGDirectDisplayID { display.id }
}

@MainActor
@Observable
final class AppModel {
    private(set) var displays: [DisplayState] = []
    private(set) var countdown: (display: CGDirectDisplayID, countdown: RevertCountdown)? = nil

    @ObservationIgnored private let store = SettingsStore()
    @ObservationIgnored private var monitor: DisplayMonitor?
    // Kept apart from `displays`, so a refresh doesn't drop them.
    @ObservationIgnored private var notices: [DisplayKey: String] = [:]

    func start() {
        refresh()
        let monitor = DisplayMonitor { [weak self] _ in self?.refresh() }
        monitor.start()
        self.monitor = monitor
    }

    func refresh() {
        let found = DisplaySystem.externalDisplays()
        let settings = store.settings
        notices = notices.filter { key, _ in found.contains { $0.key == key } }
        displays = found.map { display in
            DisplayState(display: display, catalog: DisplaySystem.catalog(for: display.id),
                         settings: settings[display.key], notice: notices[display.key])
        }
    }

    func select(_ option: SizeOption, on id: CGDirectDisplayID) {
        guard let state = state(of: id) else { return }
        switchMode(of: state, to: state.catalog.resolve(size: option.size, hidpi: option.hidpi, rate: nil))
    }

    func select(rate: RefreshRate, on id: CGDirectDisplayID) {
        guard let state = state(of: id), let current = state.catalog.current else { return }
        switchMode(of: state, to: state.catalog.resolve(size: current.size, hidpi: current.isHiDPI, rate: rate))
    }

    func setKeepMode(_ on: Bool, on id: CGDirectDisplayID) {
        guard let state = state(of: id) else { return }
        store.update(state.display.key) { settings in
            settings.keepMode = on
            if on, let current = state.catalog.current { settings.savedMode = current.choice }
        }
        refresh()
    }

    func setShowAllSizes(_ on: Bool, on id: CGDirectDisplayID) {
        guard let state = state(of: id) else { return }
        store.update(state.display.key) { $0.showAllSizes = on }
        refresh()
    }

    // Every switch the user asks for goes through here.
    private func switchMode(of state: DisplayState, to resolved: Result<DisplayModeInfo, ResolveError>) {
        let key = state.display.key
        switch resolved {
        case .success(let target):
            guard target.choice != state.catalog.current?.choice else { return }
            do {
                try DisplaySystem.apply(target, to: state.id)
                // Like the CLI: only a mode the display really took gets saved.
                if DisplaySystem.catalog(for: state.id).current?.choice == target.choice {
                    store.update(key) { $0.savedMode = target.choice }
                    notices[key] = nil
                } else {
                    notices[key] = "\(state.display.name) didn't switch to that mode."
                }
            } catch {
                notices[key] = error.message(for: state.display)
            }
        case .failure:
            notices[key] = DisplayError.modeNotFound.message(for: state.display)
        }
        refresh()
    }

    private func state(of id: CGDirectDisplayID) -> DisplayState? {
        displays.first { $0.id == id }
    }

    #if DEBUG
    func loadSample() {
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
        for (width, height) in [(1600, 900), (1920, 1080), (2048, 1152), (2304, 1296)] {
            add(width, height, hidpi: true)
        }
        let catalog = ModeCatalog(modes: modes, currentID: modes.first { $0.width == 1920 && $0.refreshRate == 144 }?.id)
        var settings = DisplaySettings()
        settings.savedMode = catalog.current?.choice
        let display = ExternalDisplay(id: 9_999, key: DisplayKey(vendor: 0x5a63, model: 0x3041, serial: 0x1010101),
                                      name: "VX2756-2K-PRO")
        displays = [DisplayState(display: display, catalog: catalog, settings: settings, notice: nil)]
    }
    #endif
}
