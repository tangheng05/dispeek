import Foundation

public struct DisplaySettings: Codable, Equatable, Sendable {
    public var savedMode: ModeChoice? = nil
    public var keepMode = true
    public var favorites: [LogicalSize]? = nil
    public var showAllSizes = false
    public var softwareDim: Double? = nil
    // The monitor's raw brightness after it was set to 0, if it stops above that.
    public var backlightFloor: Int? = nil
    // Nil until the user changes the defaults; empty once they deleted all.
    public var presets: [Preset]? = nil

    public init() {}

    // Includes the sizes dispeek added, so they get a stop on the slider.
    public func shownSizes(native: LogicalSize?, installed: OverrideState) -> [LogicalSize] {
        let own: [LogicalSize] = if case .ours(let sizes) = installed { sizes } else { [] }
        return favorites ?? (native.map(ModeCatalog.defaultFavorites) ?? []) + own
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        savedMode = try c.decodeIfPresent(ModeChoice.self, forKey: .savedMode)
        keepMode = try c.decodeIfPresent(Bool.self, forKey: .keepMode) ?? true
        favorites = try c.decodeIfPresent([LogicalSize].self, forKey: .favorites)
        showAllSizes = try c.decodeIfPresent(Bool.self, forKey: .showAllSizes) ?? false
        softwareDim = try c.decodeIfPresent(Double.self, forKey: .softwareDim)
        backlightFloor = try c.decodeIfPresent(Int.self, forKey: .backlightFloor)
        presets = try c.decodeIfPresent([Preset].self, forKey: .presets)
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var displays: [String: DisplaySettings] = [:]
    public var overrides: [String: OverrideRecord] = [:]

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        displays = try c.decodeIfPresent([String: DisplaySettings].self, forKey: .displays) ?? [:]
        overrides = try c.decodeIfPresent([String: OverrideRecord].self, forKey: .overrides) ?? [:]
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
