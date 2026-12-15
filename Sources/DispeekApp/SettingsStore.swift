import DispeekCore
import Foundation

@MainActor
final class SettingsStore {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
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
}
