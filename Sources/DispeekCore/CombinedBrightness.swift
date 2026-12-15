public struct CombinedBrightness: Equatable, Sendable {
    public static let split = 25.0
    public let backlight: Double
    public let dim: Double

    init(backlight: Double, dim: Double) {
        self.backlight = backlight
        self.dim = dim
    }

    public init(slider: Double) {
        let s = min(max(slider, 0), 100)
        if s >= Self.split {
            self.init(backlight: (s - Self.split) / (100 - Self.split), dim: 1)
        } else {
            self.init(backlight: 0, dim: 0.25 + 0.75 * s / Self.split)
        }
    }

    // The backlight as the monitor's own value.
    public func raw(max: Int) -> Int { Int((backlight * Double(max)).rounded()) }

    public static func slider(backlightPercent: Int, dim: Double) -> Double {
        if dim < 1 { return (min(max(dim, 0.25), 1) - 0.25) / 0.75 * split }
        return split + Double(min(max(backlightPercent, 0), 100)) / 100 * (100 - split)
    }
}
