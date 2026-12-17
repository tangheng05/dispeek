import DispeekCore
import Foundation

@MainActor
final class SettingsStore {
    // From .build or through the `dispeek` symlink, `.standard` would be another domain than the app's.
    static let appDefaults = Bundle.main.bundleIdentifier == Dispeek.bundleID
        ? UserDefaults.standard : UserDefaults(suiteName: Dispeek.bundleID) ?? .standard

    private let defaults: UserDefaults

    init(defaults: UserDefaults = SettingsStore.appDefaults) {
        self.defaults = defaults
    }

    private(set) var settings: AppSettings {
        get { AppSettings.decode(defaults.data(forKey: "settings")) }
        set {
            let data = newValue.encoded()
            if !data.isEmpty { defaults.set(data, forKey: "settings") }
        }
    }

    func update(_ key: DisplayKey, _ change: (inout DisplaySettings) -> Void) {
        var all = settings
        change(&all[key])
        settings = all
    }

    func updateApp(_ change: (inout AppSettings) -> Void) {
        var all = settings
        change(&all)
        settings = all
    }

    func updateOverride(_ pair: String, _ record: OverrideRecord?) {
        var all = settings
        all.overrides[pair] = record
        settings = all
    }
}
