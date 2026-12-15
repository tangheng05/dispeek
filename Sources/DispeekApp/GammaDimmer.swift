import CoreGraphics

struct GammaTable: Equatable {
    var red: [CGGammaValue]
    var green: [CGGammaValue]
    var blue: [CGGammaValue]

    var peak: CGGammaValue { [red, green, blue].compactMap { $0.max() }.max() ?? 0 }

    func scaled(by factor: Double) -> GammaTable {
        let factor = CGGammaValue(factor)
        return GammaTable(red: red.map { $0 * factor }, green: green.map { $0 * factor }, blue: blue.map { $0 * factor })
    }
}

// Scales the display's own gamma table, so its color calibration stays.
@MainActor
final class GammaDimmer {
    static let minimum = 0.25
    // Kept after a disconnect: the display can come back with its table still dimmed.
    private var dimmed: [CGDirectDisplayID: (baseline: GammaTable, factor: Double)] = [:]

    // Factor 1 puts the display's own table back.
    func apply(_ factor: Double, to id: CGDirectDisplayID) {
        guard CGDisplayIsBuiltin(id) == 0, factor.isFinite else { return }
        guard factor < 1 else {
            if let table = dimmed.removeValue(forKey: id)?.baseline { _ = DisplaySystem.setGammaTable(table, of: id) }
            return
        }
        let factor = max(factor, Self.minimum)
        guard let baseline = dimmed[id]?.baseline ?? DisplaySystem.gammaTable(of: id),
              DisplaySystem.setGammaTable(baseline.scaled(by: factor), of: id) else { return }
        dimmed[id] = (baseline, factor)
    }

    // For after macOS may have reset the table. One that is still as dark as dispeek left it is no baseline.
    func recapture(_ id: CGDirectDisplayID) {
        guard let (baseline, factor) = dimmed[id], let current = DisplaySystem.gammaTable(of: id),
              Double(current.peak) > Double(baseline.peak) * (1 + factor) / 2 else { return }
        dimmed[id]?.baseline = current
    }

    func restoreAll() {
        guard !dimmed.isEmpty else { return }
        dimmed = [:]
        DisplaySystem.restoreGamma()
    }
}
