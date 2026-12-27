/// Runs each command only once the gate lets it. Delivery uses a separate one-shot path.
/// Esc stops the whole run. A correction instead drops the step before it posts input.
public struct GatedExecutor: CommandExecutor {
    public let inner: any CommandExecutor
    public let gate: SafetyGate
    /// A review requires an explicit answer. Other steps retain the interruptible countdown.
    public let confirm: @Sendable (Confirmation) async -> Bool
    /// It runs a question, which changes nothing (`SafetyGate.question`).
    public var answersOnly = false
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

    public func shows(_ number: Int, on observation: Sight) async throws -> Bool {
        try await inner.shows(number, on: observation)
    }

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
        let (verdict, move) = await verdict(command, on: observation)
        GateClock.current?.checked(clock.now - checking)
        switch verdict {
        case .go: break
        case .confirm(let confirmation):
            if confirmation.needsDraft && isLive { try await send(command, on: observation) }
            try await countdown(confirmation)
        case .refuse(let why): throw StepRefusal(why)
        }
        // The gate can take seconds, and nobody else saw the screen for this press.
        if NamedPress.pressing, case .pressControl(let number) = command,
            try await !inner.shows(number, on: observation)
        {
            throw StepRefusal("#\(number) was covered or turned off since the picture: look again")
        }
        // Stopped while the gate waited: nothing is posted.
        try Self.stillWanted()
        let effect = try await CalendarDesk.CheckedMove.$current.withValue(move) {
            try await inner.perform(command, on: observation)
        }
        readBack.ran(command, pid: observation.pid, effect: effect)
        return effect
    }

    public func countdown(_ confirmation: Confirmation) async throws {
        let clock = ContinuousClock()
        let waiting = clock.now
        let going = await confirm(confirmation)
        GateClock.current?.waited(clock.now - waiting)
        if !going, RunReplies.current?.pending != true { throw AgentError.stopped }
        try Self.stillWanted()
    }

    /// Throws when the run was stopped or the user changed the request.
    static func stillWanted() throws {
        try Task.checkCancellation()
        if RunReplies.current?.pending == true { throw StepRefusal("the user changed the request") }
    }
}
