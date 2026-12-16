import Foundation

public struct Preset: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    // Without a size, the mode stays as it is.
    public var size: LogicalSize?
    public var hidpi: Bool?
    public var rate: RefreshRate?
    // Slider positions, 0…100; brightness includes the dimmed part.
    public var brightness: Int?
    public var contrast: Int?
    public var shortcut: KeyCombo?

    public init(id: UUID = UUID(), name: String, size: LogicalSize? = nil, hidpi: Bool? = nil, rate: RefreshRate? = nil,
                brightness: Int? = nil, contrast: Int? = nil, shortcut: KeyCombo? = nil) {
        self.id = id
        self.name = name
        self.size = size
        self.hidpi = hidpi
        self.rate = rate
        self.brightness = brightness
        self.contrast = contrast
        self.shortcut = shortcut
    }

    // Leaves the rate open: a fixed one would ask to keep it each time.
    public init(name: String, mode: DisplayModeInfo?, brightness: Double?, contrast: Int?) {
        self.init(name: name, size: mode?.size, hidpi: mode?.isHiDPI, brightness: brightness.map { Int($0.rounded()) }, contrast: contrast)
    }

    public mutating func rename(to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { self.name = name }
    }

    // Not saved until the user changes something, so the IDs are fixed.
    public static func defaults(native: LogicalSize) -> [Preset] {
        [("Big text", 0.75), ("More space", 0.8)].enumerated().map { index, preset in
            Preset(id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, UInt8(index + 1))),
                   name: preset.0, size: native.scaled(by: preset.1), hidpi: true)
        }
    }

    public static func find(_ name: String, in presets: [Preset]) -> Preset? {
        let name = name.lowercased()
        guard !name.isEmpty else { return nil }
        let exact = presets.filter { $0.name.lowercased() == name }
        let matches = exact.isEmpty ? presets.filter { $0.name.lowercased().hasPrefix(name) } : exact
        return matches.count == 1 ? matches[0] : nil
    }

    // Nil if the preset leaves the mode alone.
    public func resolve(in catalog: ModeCatalog) -> Result<DisplayModeInfo?, ResolveError> {
        guard let size else { return .success(nil) }
        return catalog.resolve(size: size, hidpi: hidpi, rate: rate).map { $0 }
    }

    public var levels: [(vcp: VCP, percent: Int)] {
        [brightness.map { (.brightness, $0) }, contrast.map { (.contrast, $0) }].compactMap { $0 }
    }

    // `brightness` and `contrast` are the sliders, nil while the monitor doesn't answer.
    public func isActive(in catalog: ModeCatalog, brightness: Double?, contrast: Int?) -> Bool {
        guard size != nil || self.brightness != nil || self.contrast != nil,
              case .success(let mode) = resolve(in: catalog) else { return false }
        if let mode, mode.choice != catalog.current?.choice { return false }
        if let wanted = self.brightness, wanted != brightness.map({ Int($0.rounded()) }) { return false }
        if let wanted = self.contrast, wanted != contrast { return false }
        return true
    }

    public func sizeText(_ shown: (LogicalSize) -> String = \.description) -> String? {
        size.map { shown($0) + (hidpi == true ? " HiDPI" : "") }
    }

    public func summary(_ shown: (LogicalSize) -> String = \.description) -> String {
        [sizeText(shown), size == nil ? nil : rate?.description,
         brightness.map { "brightness \($0) %" }, contrast.map { "contrast \($0) %" }]
            .compactMap { $0 }.joined(separator: ", ")
    }
}

extension DisplaySettings {
    // The user's own, or the defaults this monitor has sizes for.
    public func shownPresets(in catalog: ModeCatalog) -> [Preset] {
        presets ?? catalog.native.map(Preset.defaults)?.filter { (try? $0.resolve(in: catalog).get()) != nil } ?? []
    }

    // Changing a default makes the list the user's own.
    public mutating func editPresets(in catalog: ModeCatalog, _ change: (inout [Preset]) -> Void) {
        let old = shownPresets(in: catalog)
        var new = old
        change(&new)
        if new != old { presets = new }
    }
}

extension [Preset] {
    public mutating func update(_ id: UUID, _ change: (inout Preset) -> Void) {
        if let index = firstIndex(where: { $0.id == id }) { change(&self[index]) }
    }

    public mutating func move(_ id: UUID, by offset: Int) {
        guard let index = firstIndex(where: { $0.id == id }), indices.contains(index + offset) else { return }
        insert(remove(at: index), at: index + offset)
    }

    public var freeName: String {
        let taken = Set(map { $0.name.lowercased() })
        let names = ["New preset"] + (2...count + 2).map { "New preset \($0)" }
        return names.first { !taken.contains($0.lowercased()) } ?? names[0]
    }
}
