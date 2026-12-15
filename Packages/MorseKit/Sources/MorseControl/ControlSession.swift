import Foundation
import Observation

/// The visible session owns the authority to perform a requested task.
/// All asynchronous continuations have to belong to its current request.
@MainActor
@Observable
public final class ControlSession {
    public private(set) var state: ControlState = .ready {
        didSet { onChange?(state) }
    }
    @ObservationIgnored public var onChange: ((ControlState) -> Void)?
    public private(set) var app = ""
    public private(set) var request = ""
    public var review: ControlReview? {
        if case .review(let step) = state { return step }
        return nil
    }
    public var choices: ControlChoices? {
        if case .choosing(let choices) = state { return choices }
        return nil
    }

    public var canFollow: Bool {
        if case .pointing = state { return followUp != nil }
        return false
    }

    public var canPlan: Bool {
        guard case .failed(let issue) = state, observation != nil else { return false }
        return [.unsupported, .noMatch, .ambiguous].contains(issue)
    }

    /// A failed on-device suggestion can still be shared, but asking the
    /// same model to try the same window again would repeat the request.
    public var canPlanLocally: Bool { canPlan && planner == nil }

    public var checkpoint: ControlCheckpoint? {
        if case .checking(let check) = state { return check }
        return nil
    }

    @ObservationIgnored private let desktop: any ControlDesktop
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var observation: ControlScene?
    @ObservationIgnored private var numbered = false
    @ObservationIgnored private var followUp: ControlStep?
    @ObservationIgnored private var focusedField: ControlTarget?
    @ObservationIgnored private var remaining: [ControlCommand] = []
    @ObservationIgnored private var awaitingPicture: ControlCommand?
    public var canLook: Bool { awaitingPicture != nil && observation != nil }

    @ObservationIgnored private var planner: ControlPlanner?
    @ObservationIgnored private var previousSteps: [String] = []

    public private(set) var activeStep: ControlStep?

    public init(desktop: any ControlDesktop) {
        self.desktop = desktop
    }

    public func stop(_ reason: ControlIssue? = nil) {
        generation = UUID()
        request = ""
        clear()
        app = ""
        state = reason.map(ControlState.failed) ?? .ready
    }

    private func clear() {
        activeStep = nil
        awaitingPicture = nil
        observation = nil
        numbered = false
        followUp = nil
        focusedField = nil
        remaining.removeAll()
        planner = nil
        previousSteps.removeAll()
        desktop.clear()
    }

    private func current(_ id: UUID) -> Bool {
        generation == id && !Task.isCancelled
    }

    private func end(_ outcome: ControlState) {
        clear()
        state = outcome
    }

    /// A share offer belongs to this window even when parsing failed before
    /// Morse had any reason to inspect its controls. Keep the binding until
    /// the user changes the request, shares it or closes Control.
    private func offer(_ issue: ControlIssue, in scene: ControlScene) {
        remaining.removeAll()
        // Keep completed steps until the request ends. A planner picking
        // up a partial routine must know what has already happened.
        observation = scene
        app = scene.app
        state = .failed(issue)
    }

    private func unsupported(_ id: UUID) async {
        state = .reading
        do {
            let scene = try await desktop.read(.window)
            guard current(id) else { return }
            offer(.unsupported, in: scene)
        } catch {
            if current(id) { end(.failed(error as? ControlIssue ?? .unavailable)) }
        }
    }

    public func submit(_ text: String, local: ControlPlanner? = nil) async {
        let spoken = ControlCommand.normalize(text).trimmingCharacters(in: .punctuationCharacters)
        if let choices, let number = ControlChoices.number(spoken) {
            return await choose(number, in: choices.id)
        }
        if ["do it", "click it", "press it", "go ahead"].contains(spoken) {
            guard canFollow, let followUp, observation != nil else { return stop(.changed) }
            self.followUp = nil
            state = .review(ControlReview(step: followUp, app: app, provider: nil))
            return
        }
        stop()
        request = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !request.isEmpty else { return }
        guard request.utf8.count <= 4000, ControlPolicy.printable(request) else { return stop(.unsupported) }
        if let refusal = ControlCommand.refusal(request) { return stop(refusal) }
        guard let commands = ControlCommand.parse(request) else {
            if let local, request.utf8.count <= 1000 {
                planner = local
                return await propose(generation)
            }
            return await unsupported(generation)
        }
        remaining = commands
        await advance(generation)
    }

    private func advance(_ id: UUID, previous: ControlScene? = nil, expectedPID: Int32? = nil) async {
        guard current(id), !remaining.isEmpty else { return }
        state = .reading
        do {
            let next = remaining.removeFirst()
            let destination = if case .type = next { focusedField } else { nil as ControlTarget? }
            let scene = try await desktop.read(next.scope, after: previous, pid: expectedPID, field: destination)
            guard current(id) else { return }
            app = scene.app
            numbered = false
            try await resolve(next, scene: scene, id: id)
        } catch {
            if current(id) { end(.failed(error as? ControlIssue ?? .unavailable)) }
        }
    }

    /// Resume only the unresolved instruction, never repeat earlier actions.
    public func look() async {
        guard let next = awaitingPicture, let first = observation, desktop.allowsPicture else { return }
        let id = generation
        awaitingPicture = nil
        state = .looking
        do {
            let seen = try await desktop.read(.visual, after: first)
            guard current(id) else { return }
            try await resolve(next, scene: seen, id: id, looked: true)
        } catch {
            if current(id) { end(.failed(error as? ControlIssue ?? .picture)) }
        }
    }

    public func page(_ id: UUID, forward: Bool) {
        guard let choices, id == choices.id, let next = choices.turn(forward: forward) else { return }
        state = .choosing(next)
    }

    public func choose(_ number: Int, in id: UUID) async {
        guard let choices, choices.id == id, let scene = observation else { return }
        let targets = choices.visible
        guard number > 0, number <= targets.count else {
            state = .choosing(choices)
            return
        }
        let target = targets[number - 1]
        numbered = true
        let command = choices.command == .browse ? ControlCommand.press(target.name) : choices.command
        do {
            try await resolve(command, scene: scene, id: generation, selection: target)
        } catch {
            end(.failed(error as? ControlIssue ?? .changed))
        }
    }

    private func resolve(
        _ next: ControlCommand, scene: ControlScene, id: UUID,
        selection: ControlTarget? = nil, looked: Bool = false
    ) async throws {
        if next.requiresCua && !scene.supportsCua { throw ControlIssue.needsCua }
        let targets = selection.map { [$0] } ?? scene.targets
        switch next.resolve(in: targets, applications: scene.applications) {
        case .missing:
            if case .open = next { throw ControlIssue.appNotFound }
            if case .type = next { throw ControlIssue.noField }
            if scene.supportsCua, !looked, selection == nil, next.mayLook {
                awaitingPicture = next
                observation = scene
                if desktop.allowsPicture { return await look() }
                state = .failed(.noMatch)
                return
            }
            return offer(.noMatch, in: scene)
        case .ambiguous:
            guard let options = ControlChoices(next, scene: scene) else { return offer(.ambiguous, in: scene) }
            observation = scene
            state = .choosing(options)
        case .disabled: throw ControlIssue.disabled
        case .already(let message):
            if remaining.isEmpty { end(.finished(message)) } else { await advance(id, previous: scene) }
        case .ready(.show(let target)):
            remaining.removeAll()
            let command: ControlCommand
            if case .showSetting(_, let desired) = next {
                command = .set(target.name, desired)
            } else {
                command = .press(target.name)
            }
            if !target.handOff, case .ready(let action) = command.resolve(in: targets) {
                observation = scene
                followUp = action
                state = .pointing(target)
            } else {
                end(.pointing(target))
            }
        case .ready(let step):
            if let target = step.target, target.handOff { return end(.pointing(target)) }
            observation = scene
            if step.needsPicture, !looked, selection == nil {
                awaitingPicture = next
                if desktop.allowsPicture { return await look() }
                state = .failed(.picture)
                return
            }
            let review = ControlReview(step: step, app: scene.app, provider: nil)
            if !numbered, step.routine(in: scene.app) {
                await execute(review)
            } else {
                state = .review(review)
            }
        }
    }

    /// Called only by the explicit "Share & plan" button. Starting a new request
    /// always goes back to local mode.
    public func plan(with model: ControlPlanner) async {
        guard canPlan, let offered = observation else { return }
        awaitingPicture = nil
        remaining.removeAll()
        planner = model
        await propose(generation, previous: offered)
    }

    private func propose(
        _ id: UUID, previous: ControlScene? = nil, followingPlan: Bool = false, field: ControlTarget? = nil
    ) async {
        guard let planner, current(id) else { return }
        guard planner.allowed() else { return end(.failed(.changed)) }
        if planner.picture, !desktop.allowsPicture { return end(.failed(.picture)) }
        state = planner.picture ? .looking : .planning(planner.name)
        do {
            let scene = try await desktop.read(planner.picture ? .visual : .controls, after: previous, field: field)
            guard current(id) else { return }
            app = scene.app
            if planner.picture { state = .planning(planner.name) }
            let next = try await planner.suggest(goal: request, scene: scene, previous: previousSteps)
            guard current(id) else { return }
            guard let (step, more) = next else {
                if previous == nil { return offer(.noMatch, in: scene) }
                return end(followingPlan ? .finished("No more steps") : .failed(.noMatch))
            }
            guard step.isScroll || !previousSteps.contains(step.title) else { throw ControlIssue.provider }
            if step.needsPicture { state = .looking }
            let fresh = try await desktop.read(step.scope, after: scene)
            guard current(id) else { return }
            try fresh.validate(step, against: scene)
            if ControlCommand.isPointing(request) {
                guard let target = step.target else { return end(.failed(.noMatch)) }
                // A model-assisted pointer is never a shortcut to approving its proposed action.
                return end(.pointing(target))
            }
            observation = fresh
            state = .review(ControlReview(step: step, app: fresh.app, provider: planner.name, continues: more))
        } catch {
            if current(id) { end(.failed(error as? ControlIssue ?? .provider)) }
        }
    }

    public func approve(_ reviewID: UUID) async {
        guard let review, review.id == reviewID else { return }
        await execute(review)
    }

    private func execute(_ review: ControlReview) async {
        guard let original = observation, !Task.isCancelled else { return }
        guard planner?.allowed() != false else { return end(.failed(.changed)) }
        let id = generation
        observation = nil
        activeStep = review.step
        state = .performing(review.step.title)
        guard current(id) else { return }
        do {
            let destination = if case .type = review.step { focusedField } else { nil as ControlTarget? }
            let fresh = try await desktop.read(review.step.scope, after: original, field: destination)
            guard current(id) else { return }
            guard planner?.allowed() != false else { throw ControlIssue.changed }
            try fresh.validate(review.step, against: original, numbered: numbered)
            let receipt = try await desktop.perform(review.step, in: fresh)
            guard current(id) else { return }
            activeStep = nil
            if receipt.verified, let field = review.step.focusedField { focusedField = field }
            if !receipt.verified {
                if review.step.canCheck, review.continues || !remaining.isEmpty {
                    return try await checkResult(of: review, in: fresh, id: id)
                }
                end(.uncertain(receipt.message))
            } else if review.continues {
                previousSteps.append(review.step.title)
                await propose(id, previous: fresh, followingPlan: true, field: review.step.focusedField)
            } else if !remaining.isEmpty {
                previousSteps.append(review.step.title)
                switch review.step {
                case .open:
                    guard let opened = receipt.openedPID else { throw ControlIssue.changed }
                    await advance(id, expectedPID: opened)
                default: await advance(id, previous: fresh)
                }
            } else {
                end(.finished(receipt.message))
            }
        } catch {
            if current(id) { end(.failed(error as? ControlIssue ?? .driver)) }
        }
    }

    private func checkResult(of review: ControlReview, in scene: ControlScene, id: UUID) async throws {
        // A shortcut may intentionally open a different tab. Let the app
        // settle, then bind the question to the result the user can see.
        try await Task.sleep(for: .milliseconds(160))
        guard current(id) else { return }
        let result = try await desktop.read(.window, pid: scene.pid)
        guard current(id) else { return }
        guard result.app == scene.app else { throw ControlIssue.changed }
        if case .window = review.step, !result.sameWindow(as: scene) { throw ControlIssue.changed }
        observation = result
        state = .checking(
            ControlCheckpoint(title: review.step.title, provider: review.continues ? review.provider : nil))
    }

    public func confirm(_ checkID: UUID) async {
        guard let checkpoint, checkpoint.id == checkID, let result = observation else { return }
        observation = nil
        previousSteps.append(checkpoint.title)
        if checkpoint.provider != nil {
            await propose(generation, previous: result, followingPlan: true)
        } else {
            await advance(generation, previous: result)
        }
    }
}

private extension ControlStep {
    var canCheck: Bool {
        switch self {
        case .scroll, .key, .press, .gesture, .menu, .window: true
        case .open, .focus, .set, .type, .show: false
        }
    }
}
