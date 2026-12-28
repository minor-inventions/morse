import Foundation
import MorseContext

extension AgentRun.State {
    /// Only ask about a binary state. Neither labels nor field contents go into the answer.
    func checkboxAnswer() async throws -> AgentRun.Ending? {
        guard run.task == run.said, RunReplies.current?.pending != true,
            let match = run.task.wholeMatch(of: /(?i)is the ([a-z]+(?: [a-z]+){0,3}) checkbox checked\??/)
        else { return nil }
        try Task.checkCancellation()
        let sight = try await run.observer.observeControls()
        let label = String(match.1)
        var result = AgentRun.Ending.asked("I couldn’t verify that checkbox. Can you check it?", choices: [])
        if let box = sight.uniqueControl(label, role: "checkbox"), box.value == "0" || box.value == "1",
            try await confirmed(box, value: box.value, on: sight)
        {
            result = .done(box.value == "1" ? "Yes, it’s checked." : "No, it’s unchecked.")
        }
        try Task.checkCancellation()
        guard RunReplies.current?.finishIfEmpty() != false else { return nil }
        return result
    }

    private var quotedEdit: (label: String, text: String)? {
        guard run.quick, run.task == run.said, run.executor.isLive, !run.executor.answersOnly,
            let match = run.task.wholeMatch(of: #/(?i)set the ([a-z]+) field to "([a-z0-9 ]{1,64})"\.?/#)
        else { return nil }
        return (String(match.1), String(match.2))
    }

    /// Give the ordinary line handler exactly one step. Even a refusal may have posted
    /// input, so never hand the same request to the planner afterwards.
    mutating func directEdit(on sight: Sight) async throws -> AgentRun.Ending? {
        guard run.executor.reachesBehind, let edit = quotedEdit else { return nil }
        let check = AgentRun.Ending.asked("Can you check the field before continuing?", choices: [])
        guard edit.text == edit.text.trimmingCharacters(in: .whitespaces),
            sight.page?.loading(since: nil) != true,
            let field = sight.uniqueControl(edit.label, role: "text field"),
            field.value?.isEmpty != false, sight.handles?.pid == sight.pid,
            sight.handles?.element(field.number) != nil, sight.handles?.isEnabled(field.number) == true
        else { return check }
        let command = AgentCommand.typeInto(field.number, edit.text)
        guard run.executor.verifies(command, on: sight) else { return check }
        do {
            guard try await run.executor.emptyField(field.number, on: sight) else { return check }
        } catch is StepRefusal { return check }
        var tally = ReplyTally()
        let line = "type #\(field.number) \"\(edit.text)\""
        let outcome = try await DirectEdit.$observer.withValue(run.observer) {
            try await handle(.command(command, line: line), on: sight, tally: &tally)
        }
        switch outcome {
        case .finished(let summary): return .done(summary)
        case .asked(let question, let choices): return .asked(question, choices: choices)
        case .next, .lookAgain: return check
        }
    }

    enum SingleEdit {
        case plan, clarify, check(AppControl, String)
    }

    /// Never authorize input here. Reject a conflicting first write before the ordinary gate.
    func singleEdit(_ command: AgentCommand, on sight: Sight) -> SingleEdit {
        guard case .typeInto(let number, let text) = command, let edit = quotedEdit else { return .plan }
        guard edit.text == text, let field = sight.uniqueControl(edit.label, role: "text field"),
            field.number == number
        else { return .clarify }
        return (field.value ?? "").isEmpty ? .check(field, text) : .plan
    }

    /// Only a verified first line can finish here, before any streamed tail.
    func completedEdit(_ field: AppControl, text: String, on sight: Sight) async throws -> AgentRun.Outcome {
        let verified = try await confirmed(field, value: text, on: sight)
        try Task.checkCancellation()
        guard RunReplies.current?.finishIfEmpty() != false else { return .lookAgain }
        return verified ? .finished("Entered the text.") : .asked("Can you check the field before continuing?", [])
    }

    /// Read without a screenshot. A reused number, matching text elsewhere or changed focus
    /// cannot stand in for the same visible Accessibility element.
    private func confirmed(_ control: AppControl, value: String?, on sight: Sight) async throws -> Bool {
        try Task.checkCancellation()
        guard let original = sight.handles?.element(control.number), let label = control.label else { return false }
        let fresh = try await run.observer.observeControls()
        guard sight.pid == fresh.pid, sight.app == fresh.app, sight.window == fresh.window,
            sight.windowFrame == fresh.windowFrame, let current = fresh.uniqueControl(label, role: control.role),
            current.frame == control.frame, current.value == value,
            let handle = fresh.handles?.element(current.number), CFEqual(original, handle)
        else { return false }
        do {
            return try await run.executor.shows(current.number, on: fresh)
        } catch is StepRefusal {
            return false
        }
    }
}

enum DirectEdit {
    @TaskLocal static var observer: (any Observer)?
}

extension Sight {
    func uniqueControl(_ label: String, role: String) -> AppControl? {
        guard pid != nil, app != nil, front == nil, !partial, !stillLoading, let windowFrame else { return nil }
        let matches = controls.filter {
            $0.label?.lowercased() == label.lowercased() || $0.title?.lowercased() == label.lowercased()
        }
        guard matches.count == 1, let control = matches.first, !control.secure, control.role == role,
            control.label?.lowercased() == label.lowercased(), control.frame.width > 2, control.frame.height > 2,
            windowFrame.contains(control.frame)
        else { return nil }
        return control
    }
}
