public enum BrightnessStep {
    // 0…100 on a grid of 1/16 (fine: 1/64); a value between two marks moves to the next one.
    public static func next(_ value: Double, up: Bool, fine: Bool) -> Double {
        let size = 100 / (fine ? 64.0 : 16.0)
        let position = min(max(value, 0), 100) / size
        let mark = up ? (position + 1e-6).rounded(.down) + 1 : (position - 1e-6).rounded(.up) - 1
        return min(max(mark * size, 0), 100)
    }
}
