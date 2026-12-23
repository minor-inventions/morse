import Foundation

/// Runs each command only once the gate lets it: a risky one waits on `confirm`, the countdown.
/// Esc stops the whole run. A correction instead drops the step before it posts input.
public struct GatedExecutor: CommandExecutor {
    public let inner: any CommandExecutor
    public let gate: SafetyGate
    /// True when the countdown ran out, false when the user stopped it.
    public let confirm: @Sendable (Confirmation) async -> Bool
    /// The run's last typing, checked before its next step.
    let readBack = ReadBack()

    public init(
        _ inner: any CommandExecutor, gate: SafetyGate, confirm: @escaping @Sendable (Confirmation) async -> Bool
    ) {
        self.inner = inner
        self.gate = gate
        self.confirm = confirm
    }

    public var isLive: Bool { inner.isLive }
    public var reachesBehind: Bool { inner.reachesBehind }

    public func prepare(_ observation: Sight) async {
        await inner.prepare(observation)
    }

    public func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
        let clock = ContinuousClock()
        let checking = clock.now
        if inner.isLive {
            do {
                try await readBack.check(before: command, reading: gate.targets)
            } catch {
                GateClock.current?.checked(clock.now - checking)
                throw error
            }
        }
        let verdict = await gate.check(command, on: observation)
        GateClock.current?.checked(clock.now - checking)
        if case .confirm(let confirmation) = verdict {
            let waiting = clock.now
            let going = await confirm(confirmation)
            GateClock.current?.waited(clock.now - waiting)
            if !going, RunReplies.current?.pending != true { throw AgentError.stopped }
        }
        // Stopped while the gate or the countdown waited: nothing is posted.
        try Task.checkCancellation()
        if RunReplies.current?.pending == true { throw StepRefusal("the user changed the request") }
        let effect = try await inner.perform(command, on: observation)
        readBack.ran(command, pid: observation.pid, effect: effect)
        return effect
    }
}
