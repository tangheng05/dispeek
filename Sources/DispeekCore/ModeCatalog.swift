public struct SizeOption: Equatable, Identifiable, Sendable {
    public let size: LogicalSize
    public let hidpi: Bool
    public let isNative: Bool
    public let isCurrent: Bool

    public init(size: LogicalSize, hidpi: Bool, isNative: Bool, isCurrent: Bool) {
        self.size = size
        self.hidpi = hidpi
        self.isNative = isNative
        self.isCurrent = isCurrent
    }

    public var id: String { "\(size)-\(hidpi ? "hidpi" : "lodpi")" }
}

public enum ResolveError: Error, Equatable, Sendable {
    case noSuchSize(LogicalSize)
    case noSuchDensity(LogicalSize, hidpi: Bool)
    case noSuchRate(RefreshRate, available: [RefreshRate])
}

public struct ModeCatalog: Sendable {
    public let usable: [DisplayModeInfo]
    public let current: DisplayModeInfo?

    public init(modes: [DisplayModeInfo], currentID: Int32?) {
        usable = modes.filter(\.usableForDesktopGUI)
        current = currentID.flatMap { id in modes.first { $0.id == id } }
    }

    public var native: LogicalSize? {
        usable.first { $0.isNative && !$0.isHiDPI }?.size
    }

    public var hasHiDPIAboveHalf: Bool {
        guard let native else { return false }
        return usable.contains { $0.isHiDPI && $0.width * 2 > native.width }
    }

    public func sizeOptions(favorites: [LogicalSize], showAll: Bool) -> [SizeOption] {
        var found: [String: SizeOption] = [:]
        func add(_ size: LogicalSize, _ hidpi: Bool) {
            let option = SizeOption(size: size, hidpi: hidpi, isNative: size == native && !hidpi,
                                    isCurrent: current.map { $0.size == size && $0.isHiDPI == hidpi } ?? false)
            found[option.id] = option
        }
        if showAll {
            for size in Set(usable.map(\.size)) {
                add(size, usable.contains { $0.size == size && $0.isHiDPI })
            }
        } else {
            for size in favorites where usable.contains(where: { $0.size == size && $0.isHiDPI }) {
                add(size, true)
            }
            if let native { add(native, false) }
            if let current, current.usableForDesktopGUI { add(current.size, current.isHiDPI) }
        }
        return found.values.sorted { $0.size != $1.size ? $0.size < $1.size : !$0.hidpi && $1.hidpi }
    }

    public func rates(for size: LogicalSize, hidpi: Bool) -> [RefreshRate] {
        Set(usable.filter { $0.size == size && $0.isHiDPI == hidpi }.map(\.rate)).sorted(by: >)
    }

    public func resolve(size: LogicalSize, hidpi: Bool?, rate: RefreshRate?) -> Result<DisplayModeInfo, ResolveError> {
        let sameSize = usable.filter { $0.size == size }
        guard !sameSize.isEmpty else { return .failure(.noSuchSize(size)) }
        let density: Bool
        if let hidpi {
            guard sameSize.contains(where: { $0.isHiDPI == hidpi }) else {
                return .failure(.noSuchDensity(size, hidpi: hidpi))
            }
            density = hidpi
        } else {
            density = sameSize.contains { $0.isHiDPI }
        }
        let candidates = sameSize.filter { $0.isHiDPI == density }
        let available = rates(for: size, hidpi: density)
        let wanted: RefreshRate
        if let rate {
            wanted = rate
        } else if let currentRate = current?.rate, available.contains(currentRate) {
            wanted = currentRate
        } else {
            wanted = available[0]
        }
        guard let match = candidates.first(where: { $0.rate == wanted }) else {
            return .failure(.noSuchRate(wanted, available: available))
        }
        return .success(match)
    }

    public func mode(for choice: ModeChoice) -> DisplayModeInfo? {
        usable.first { $0.choice == choice }
    }

    // What Settings offers: half of native up to just below it, in the panel's own shape.
    public static func hidpiSteps(native: LogicalSize) -> [LogicalSize] {
        let steps = stride(from: 50, to: 100, by: 5).map { native.scaled(by: Double($0) / 100) }
        return Set(steps + defaultFavorites(native: native)).sorted()
    }

    public static func defaultFavorites(native: LogicalSize) -> [LogicalSize] {
        [0.625, 0.75, 0.8, 0.9].map(native.scaled)
    }
}
