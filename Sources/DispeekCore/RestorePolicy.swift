import Foundation

public enum RestoreDecision: Equatable, Sendable {
    case none
    case adopt(ModeChoice)
    case switchTo(DisplayModeInfo)
    case unavailable(ModeChoice)
    case paused
}

public struct RestorePolicy: Sendable {
    private let limit: Int
    private let window: TimeInterval
    private let settleGuard: TimeInterval
    private var lastEvent: Date?
    private var corrections: [Date] = []

    public init(limit: Int = 3, window: TimeInterval = 60, settleGuard: TimeInterval = 5) {
        self.limit = limit
        self.window = window
        self.settleGuard = settleGuard
    }

    public mutating func connectedOrWoke(at date: Date) {
        lastEvent = date
    }

    public mutating func afterSettle(saved: ModeChoice?, keepMode: Bool, catalog: ModeCatalog, at date: Date) -> RestoreDecision {
        guard keepMode, let saved, catalog.current?.choice != saved else { return .none }
        let window = window
        corrections.removeAll { date.timeIntervalSince($0) >= window }
        if corrections.count >= limit { return .paused }
        guard let mode = catalog.mode(for: saved) else { return .unavailable(saved) }
        corrections.append(date)
        return .switchTo(mode)
    }

    public func modeChanged(saved: ModeChoice?, keepMode: Bool, current: ModeChoice, expected: ModeChoice?, at date: Date) -> RestoreDecision {
        guard keepMode, let saved, current != expected, current != saved else { return .none }
        if let lastEvent, date.timeIntervalSince(lastEvent) < settleGuard { return .none }
        return .adopt(current)
    }
}
