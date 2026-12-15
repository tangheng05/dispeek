import CoreGraphics

struct GammaTable: Equatable {
    var red: [CGGammaValue]
    var green: [CGGammaValue]
    var blue: [CGGammaValue]

    var peak: Double { Double([red, green, blue].compactMap { $0.max() }.max() ?? 0) }

    func scaled(by factor: Double) -> GammaTable {
        let factor = CGGammaValue(factor)
        return GammaTable(red: red.map { $0 * factor }, green: green.map { $0 * factor }, blue: blue.map { $0 * factor })
    }
}

// Scales the display's own gamma table, so its color calibration stays.
@MainActor
final class GammaDimmer {
    static let minimum = 0.25
    // Each display's own table and the factor it's at. Kept until that table is really back, even across a disconnect.
    private var dimmed: [CGDirectDisplayID: (own: GammaTable, factor: Double)] = [:]

    // Factor 1 puts the display's own table back. False if the display isn't where it should be.
    func apply(_ factor: Double, to id: CGDirectDisplayID) -> Bool {
        guard factor < 1 || dimmed[id] != nil else { return true }
        // An offline ID is neither built-in nor external.
        guard factor.isFinite, CGDisplayIsBuiltin(id) == 0 else { return false }
        // Gamma could reach the built-in display through a mirror set.
        guard CGDisplayIsInMirrorSet(id) == 0 else { return dimmed[id] == nil }
        guard let own = dimmed[id]?.own ?? Self.plausibleTable(of: id) else { return false }
        if factor >= 1 {
            guard DisplaySystem.setGammaTable(own, of: id) else { return false }
            dimmed[id] = nil
            return true
        }
        let factor = max(factor, Self.minimum)
        let done = DisplaySystem.setGammaTable(own.scaled(by: factor), of: id)
        dimmed[id] = (own, done ? factor : dimmed[id]?.factor ?? 1)
        return done
    }

    // `settled`: no other event is expected, so a display stuck dark gets macOS's own restore.
    func apply(_ factors: [CGDirectDisplayID: Double], settled: Bool) {
        let stuck = factors.filter { id, factor in
            recapture(id)
            return !apply(factor, to: id) && (factor >= 1 || CGDisplayIsInMirrorSet(id) == 1)
        }
        guard stuck.contains(where: { id, _ in settled || CGDisplayIsInMirrorSet(id) == 1 }) else { return }
        restoreAll()
        for (id, factor) in factors where stuck[id] == nil { _ = apply(factor, to: id) }
    }

    // For when macOS may have reset the table or loaded another color profile.
    func recapture(_ id: CGDirectDisplayID) {
        if let table = resetTable(of: id) { dimmed[id]?.own = table }
    }

    func restoreAll() {
        DisplaySystem.restoreGamma()
        for id in dimmed.keys where resetTable(of: id) != nil { dimmed[id] = nil }
    }

    // Nil while the table is still about as dark as dispeek left it.
    private func resetTable(of id: CGDirectDisplayID) -> GammaTable? {
        guard let (own, factor) = dimmed[id], let current = Self.plausibleTable(of: id),
              current.peak >= own.peak * (1 + factor) / 2 else { return nil }
        return current
    }

    // A display's own table peaks at or near 1. While it starts up or fades, the table can be darker.
    private static func plausibleTable(of id: CGDirectDisplayID) -> GammaTable? {
        DisplaySystem.gammaTable(of: id).flatMap { $0.peak >= 0.9 ? $0 : nil }
    }
}
