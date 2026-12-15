import Foundation

public struct RevertCountdown: Equatable, Sendable {
    public let previous: ModeChoice
    public let proposed: ModeChoice
    public let deadline: Date

    public init(previous: ModeChoice, proposed: ModeChoice, startedAt: Date, seconds: TimeInterval = 15) {
        self.previous = previous
        self.proposed = proposed
        deadline = startedAt + seconds
    }

    public func secondsLeft(at date: Date) -> Int {
        max(0, Int(deadline.timeIntervalSince(date).rounded(.up)))
    }

    public func isExpired(at date: Date) -> Bool { date >= deadline }

    public static func isNeeded(from: ModeChoice, to: ModeChoice) -> Bool { from.rate != to.rate }
}
