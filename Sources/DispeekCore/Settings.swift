import Foundation

public struct DisplaySettings: Codable, Equatable, Sendable {
    public var savedMode: ModeChoice? = nil
    public var keepMode = true
    public var favorites: [LogicalSize]? = nil
    public var showAllSizes = false
    public var softwareDim: Double? = nil
    // The monitor's raw brightness after it was set to 0, if it stops above that.
    public var backlightFloor: Int? = nil
    // Written back after a replug: some monitors forget values set over DDC.
    public var keepLevels = true
    // The monitor's own raw values, last set or read; brightness at its floor is 0.
    public var savedBrightness: Int? = nil
    public var savedContrast: Int? = nil
    // Nil until the user changes the defaults; empty once they deleted all.
    public var presets: [Preset]? = nil

    public init() {}

    // Includes the sizes dispeek added, so they get a stop on the slider.
    public func shownSizes(native: LogicalSize?, installed: OverrideState) -> [LogicalSize] {
        let own: [LogicalSize] = if case .ours(let sizes) = installed { sizes } else { [] }
        return favorites ?? (native.map(ModeCatalog.defaultFavorites) ?? []) + own
    }

    public func saved(_ vcp: VCP) -> Int? {
        vcp == .brightness ? savedBrightness : savedContrast
    }

    public mutating func save(_ vcp: VCP, raw: Int) {
        if vcp == .brightness { savedBrightness = raw } else { savedContrast = raw }
    }

    // What to write back after a connect, if the monitor forgot it.
    public func levelToRestore(_ vcp: VCP, current: Int, max: Int) -> Int? {
        guard keepLevels, let saved = saved(vcp), saved != current, saved <= max else { return nil }
        return saved
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        savedMode = try c.decodeIfPresent(ModeChoice.self, forKey: .savedMode)
        keepMode = try c.decodeIfPresent(Bool.self, forKey: .keepMode) ?? true
        favorites = try c.decodeIfPresent([LogicalSize].self, forKey: .favorites)
        showAllSizes = try c.decodeIfPresent(Bool.self, forKey: .showAllSizes) ?? false
        softwareDim = try c.decodeIfPresent(Double.self, forKey: .softwareDim)
        backlightFloor = try c.decodeIfPresent(Int.self, forKey: .backlightFloor)
        keepLevels = try c.decodeIfPresent(Bool.self, forKey: .keepLevels) ?? true
        savedBrightness = try c.decodeIfPresent(Int.self, forKey: .savedBrightness)
        savedContrast = try c.decodeIfPresent(Int.self, forKey: .savedContrast)
        presets = try c.decodeIfPresent([Preset].self, forKey: .presets)
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var displays: [String: DisplaySettings] = [:]
    public var overrides: [String: OverrideRecord] = [:]
    public var brightnessKeys = false
    public var welcomeShown = false

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        displays = try c.decodeIfPresent([String: DisplaySettings].self, forKey: .displays) ?? [:]
        overrides = try c.decodeIfPresent([String: OverrideRecord].self, forKey: .overrides) ?? [:]
        brightnessKeys = try c.decodeIfPresent(Bool.self, forKey: .brightnessKeys) ?? false
        welcomeShown = try c.decodeIfPresent(Bool.self, forKey: .welcomeShown) ?? false
    }

    public subscript(key: DisplayKey) -> DisplaySettings {
        get { displays[key.description] ?? DisplaySettings() }
        set { displays[key.description] = newValue }
    }

    public static func decode(_ data: Data?) -> AppSettings {
        guard let data, let settings = try? JSONDecoder().decode(AppSettings.self, from: data) else { return AppSettings() }
        return settings
    }

    public func encoded() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? encoder.encode(self)) ?? Data()
    }
}
