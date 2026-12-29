import Foundation
import MorseSearch

extension AgentRun {
    func shortcut(_ state: inout State) async throws -> Ending? {
        let replies = RunReplies.current
        // Only a direct request can reach the index. Never include a result or a correction
        // to a local lookup in the planner conversation.
        if let showFiles, let request = FileRequest.parse(task) {
            try await observer.check()
            try Task.checkCancellation()
            guard replies?.finishIfEmpty() != false else { return .done("Please try the file search again.") }
            // A bare “open PDF Expert” can name an installed app. Never guess by similarity here.
            if let appSearch, case .direct(.app(let name)) = QuickCommand.parse(task),
                request.text.caseInsensitiveCompare(name) == .orderedSame,
                await appSearch.workspace.application(named: name) != nil
            {
                try await observer.check()
                try Task.checkCancellation()
                if try await state.open(.app(name)) { return .done(nil) }
                return .asked("Which app or file should I open?", choices: [])
            }
            try Task.checkCancellation()
            await showFiles(request)
            return .done(nil)
        }
        if !executor.answersOnly, let menu = MenuCommand.parse(task) {
            return try await state.pressMenu(menu)
        }
        if planner != nil, let undone = try await calendarUndo() { return .done(undone) }
        if let command = QuickCommand.parse(task),
            let ending = try await state.open(command, using: appSearch)
        {
            return ending
        }
        return nil
    }
}

extension AgentRun.State {
    /// Only a whole, uncorrected request can take the shortcut. A reply received
    /// while MLX or Launch Services is looking up an app goes to the planner.
    mutating func open(_ command: QuickCommand, using search: AppSearch?) async throws -> AgentRun.Ending? {
        let replies = RunReplies.current
        guard replies?.pending != true else { return nil }
        try await run.observer.check()
        try Task.checkCancellation()
        let match: AppSearch.Match
        if let search {
            match = try await search.resolve(command)
        } else {
            match = command.target.map(AppSearch.Match.open) ?? .plan
        }
        try Task.checkCancellation()
        guard replies?.pending != true else { return nil }
        switch match {
        case .plan: return nil
        case .ask(let names):
            guard replies?.finishIfEmpty() != false else { return nil }
            if run.planner == nil {
                return .asked("Which app? Say “Open” and its full name.", choices: [])
            }
            return .asked("Which app should I open?", choices: names)
        case .open(let target):
            if case .description = command { try await run.observer.check() }
            try Task.checkCancellation()
            guard replies?.pending != true else { return nil }
            guard try await open(target) else {
                guard command.requiresApp, replies?.finishIfEmpty() != false else { return nil }
                return .asked("I couldn’t open that app. Which app should I use?", choices: [])
            }
            if replies?.finishIfEmpty() != false { return .done(nil) }
            interruption.record(.open(target))
            remember(QuickCommand.line(target))
            return nil
        }
    }

    mutating func open(_ target: OpenTarget) async throws -> Bool {
        let command = AgentCommand.open(target)
        let text = QuickCommand.line(target)
        let starting = clock.now
        do {
            let effect = try await QuickCommand.$opening.withValue(true) {
                try await run.executor.perform(command, on: Sight(app: nil))
            }
            let took = Self.ms(clock.now - starting)
            record(.command, verb: command.verb, took: took) { .ran(command, line: text, effect: effect, at: $0) }
        } catch is StepRefusal {
            return false
        }
        performed += 1
        if run.executor.isLive { await run.observer.follow(target) }
        return true
    }
}
