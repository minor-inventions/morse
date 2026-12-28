import MorseContext

extension MacExecutor {
    /// `type #N`: several inputs, each only while the step is still wanted. Once one landed, a
    /// refusal says so.
    func type(_ text: String, into number: Int, on observation: Sight) async throws -> String {
        let control = try Self.control(number, observation)
        guard !control.secure else { throw StepRefusal("#\(number) is a password field: the user types those") }
        guard SafetyGate.textRoles.contains(AppControls.role(named: control.role)) else {
            throw StepRefusal("#\(number) isn't a text field: press it, or type into a field")
        }
        if SafetyGate.valueOnly(control, text: text) {
            guard case .kept = try await controls.set(number, to: text, in: observation) else {
                throw SendResult.unwritten
            }
            return "set #\(number) to \(text.count) characters"
        }
        let filled = control.value?.isEmpty == false
        var focused = false
        var unconfirmed = false
        do {
            // A field already holding text is set whole; an empty one is typed into, so web
            // pages see real key events.
            if filled {
                switch try await controls.set(number, to: text, in: observation) {
                case .kept: return "set #\(number) to \(text.count) characters"
                case .unconfirmed: unconfirmed = true
                case .refused: break
                }
                try await checkPrompt()
                try GatedExecutor.stillWanted()
            }
            try await controls.focus(number, in: observation)
            focused = true
            var selected = true
            if filled {
                // A set taken late leaves the text in place, and typing it again blanks the field.
                if try await controls.holds(number, text, in: observation) {
                    return "set #\(number) to \(text.count) characters"
                }
                try await checkPrompt()
                // Cua's ⌘A selects nothing in a window behind others: the text would be added on.
                selected = try await controls.selectAll(number, in: observation)
            }
            // Another edit can autofill a later field in the same reply. Recheck the
            // original handle after focus, even if it was blank in the planner's picture.
            let verify = verifies(.typeInto(number, text), on: observation)
            if verify, try await !controls.readyForTyping(number, in: observation) {
                throw StepRefusal("#\(number) must be empty and focused. Look again before typing.")
            }
            if !selected {
                let pid = try await checkedKeys(number, observation, requireSelection: false)
                try await input.press(KeyChord([.command], "a"), pid: pid)
            }
            let pid = try await checkedKeys(number, observation, requireSelection: filled)
            try await input.type(text, pid: pid)
            if verify { try await verifyTyping(text, number, observation) }
            return "typed \(text.count) characters into #\(number)"
        } catch let refusal as StepRefusal where !refusal.inputPosted || refusal.selectionOnly {
            guard unconfirmed || (focused && !refusal.inputPosted) else { throw refusal }
            let landed =
                unconfirmed
                ? "#\(number) may already hold the text: look before typing it again"
                : "the focus or selection already changed in #\(number)"
            throw StepRefusal("\(refusal.reason) (\(landed))", inputPosted: true, selectionOnly: !unconfirmed)
        }
    }

    // A shortcut can change focus, and a successful selection request can leave only a caret.
    private func checkedKeys(_ number: Int, _ observation: Sight, requireSelection: Bool) async throws -> Int32 {
        let pid = try await keys(observation)
        try GatedExecutor.stillWanted()
        guard try controls.canType(number, in: observation, requireSelection: requireSelection) else {
            throw StepRefusal("Can't confirm the field, its text or selection. Look again before typing.")
        }
        try GatedExecutor.stillWanted()
        return pid
    }

    /// A posted keystroke can take a moment to appear. Retry the read only, never the input.
    private func verifyTyping(_ text: String, _ number: Int, _ observation: Sight) async throws {
        for attempt in 0..<2 {
            try Task.checkCancellation()
            do {
                if try await controls.holds(number, text, in: observation) { return }
            } catch is StepRefusal {
                break
            }
            if attempt == 0 { try await Task.sleep(for: .milliseconds(150)) }  // timing-ok: delayed field update
        }
        throw StepRefusal(
            "typed once into #\(number) but unverified. Check the new picture before repeating.", inputPosted: true)
    }
}
