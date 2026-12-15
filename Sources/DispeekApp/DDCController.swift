import CoreGraphics
import DispeekCore
import Foundation
import Synchronization

protocol DDCTransport: Sendable {
    func read(_ vcp: VCP) -> DDCReply
    func write(_ vcp: VCP, _ value: Int) -> Bool
}

// Transport calls run only on `queue`, one per step, and never while the state is locked.
final class DDCController: Sendable {
    typealias Completion = @MainActor (DDCReply) -> Void

    static let settleTime = 2.0
    private static let attempts = 5
    private static let gap = 0.05
    private static let retryGap = 0.02

    private struct Job {
        let vcp: VCP
        let id: CGDirectDisplayID
        var value: Int?  // nil for a read
        var completions: [Completion] = []
        var failures = 0

        var isWrite: Bool { value != nil }
        func isSame(as other: Job) -> Bool { vcp == other.vcp && id == other.id && isWrite == other.isWrite }
    }

    private struct State {
        var jobs: [Job] = []
        var transports: [CGDirectDisplayID: any DDCTransport] = [:]
        var generation = 0
        var busy: CGDirectDisplayID?
        var scheduled = false
        var readyAt = DispatchTime.now()
        var pausedUntil = DispatchTime.now()
        var asleep = false

        var paused: Bool { asleep || pausedUntil > .now() }
        mutating func pause(for seconds: Double) { pausedUntil = Swift.max(pausedUntil, .now() + seconds) }
    }

    let safeMode: Bool
    private let makeTransport: @Sendable (CGDirectDisplayID) -> (any DDCTransport)?
    private let queue = DispatchQueue(label: "dispeek.ddc", qos: .userInitiated)
    private let state = Mutex(State())

    // `transport` runs on the DDC queue; what it finds is kept until `displaysChanged`.
    init(transport: @escaping @Sendable (CGDirectDisplayID) -> (any DDCTransport)?, safeMode: Bool) {
        makeTransport = transport
        self.safeMode = safeMode
    }

    var paused: Bool { state.withLock { $0.paused } }

    // Waits for pending writes and pauses. The completion always runs once, with .invalid if there's no answer.
    func read(_ vcp: VCP, on id: CGDirectDisplayID, completion: @escaping Completion) {
        add(Job(vcp: vcp, id: id, completions: [completion]))
    }

    func set(_ vcp: VCP, percent: Int, max: Int, on id: CGDirectDisplayID) {
        guard max > 0 else { return }
        set(vcp, raw: DDCPacket.raw(percent, max: max), on: id)
    }

    // `done` runs once the value, or a newer one, was sent, given up or dropped.
    func set(_ vcp: VCP, raw: Int, on id: CGDirectDisplayID, done: (@MainActor () -> Void)? = nil) {
        add(Job(vcp: vcp, id: id, value: raw, completions: done.map { done in [{ _ in done() }] } ?? []))
    }

    func pause(for seconds: Double) {
        state.withLock { $0.pause(for: seconds) }
    }

    func setAsleep(_ asleep: Bool) {
        state.withLock { state in
            guard state.asleep != asleep else { return }
            state.asleep = asleep
            if !asleep { state.pause(for: Self.settleTime) }
            schedule(&state)
        }
    }

    // Pauses until things settle, finds the channels again, and drops what was waiting for displays that are gone.
    func displaysChanged(_ connected: Set<CGDirectDisplayID>) {
        let dropped = state.withLock { state in
            state.pause(for: Self.settleTime)
            state.generation += 1
            state.transports = [:]
            if let busy = state.busy, !connected.contains(busy) { state.busy = nil }
            let dropped = state.jobs.filter { !connected.contains($0.id) }
            state.jobs.removeAll { !connected.contains($0.id) }
            return dropped
        }
        for job in dropped { finish(job, .invalid) }
    }

    private func add(_ job: Job) {
        guard !safeMode else { return finish(job, .invalid) }
        state.withLock { state in
            if let index = state.jobs.firstIndex(where: job.isSame) {
                state.jobs[index].value = job.value
                state.jobs[index].completions += job.completions
                if job.isWrite { state.jobs[index].failures = 0 }
            } else {
                state.jobs.append(job)
            }
            schedule(&state)
        }
    }

    private func schedule(_ state: inout State) {
        guard !state.scheduled, !state.asleep, !state.jobs.isEmpty else { return }
        state.scheduled = true
        queue.asyncAfter(deadline: Swift.max(state.readyAt, state.pausedUntil)) { self.step() }
    }

    private func step() {
        let next: Job? = state.withLock { state in
            state.scheduled = false
            guard !state.paused, state.readyAt <= .now(), !state.jobs.isEmpty else {
                schedule(&state)
                return nil
            }
            let job = state.jobs.remove(at: state.jobs.firstIndex { $0.isWrite } ?? 0)
            state.busy = job.id
            return job
        }
        guard var job = next else { return }
        let transport = transport(for: job)
        // Finding the channel takes a while, so a pause or a disconnect can have come in.
        let interrupted = state.withLock { $0.paused || $0.busy == nil }
        var reply = DDCReply.invalid
        var failed = false
        if !interrupted {
            if let value = job.value {
                failed = transport?.write(job.vcp, value) != true
            } else {
                reply = transport?.read(job.vcp) ?? .invalid
                // A range of 0 can't be controlled.
                if case .value(_, max: 0) = reply { reply = .unsupported }
                failed = reply == .invalid
            }
            if failed { job.failures += 1 }
        }
        let again = (failed || interrupted) && job.failures < Self.attempts
        let done = state.withLock { state in
            state.readyAt = .now() + (failed && !job.isWrite ? Self.retryGap : Self.gap)
            // A newer value replaces a failed one.
            let requeue = again && state.busy != nil && !(job.isWrite && state.jobs.contains(where: job.isSame))
            if requeue { state.jobs.append(job) }
            state.busy = nil
            schedule(&state)
            return !requeue
        }
        guard done else { return }
        #if DEBUG
        if failed, job.isWrite, !again { NSLog("DDC: display %u didn't take VCP 0x%02x", job.id, job.vcp.rawValue) }
        #endif
        finish(job, reply)
    }

    private func transport(for job: Job) -> (any DDCTransport)? {
        let (known, generation) = state.withLock { ($0.transports[job.id], $0.generation) }
        if let known { return known }
        let found = makeTransport(job.id)
        state.withLock { if $0.generation == generation { $0.transports[job.id] = found } }
        return found
    }

    private func finish(_ job: Job, _ reply: DDCReply) {
        guard !job.completions.isEmpty else { return }
        Task { @MainActor in
            for completion in job.completions { completion(reply) }
        }
    }
}
