import Testing

@testable import MorseDecide

struct DecisionRulesTests {
    @Test(
        "Consequential labels are high risk, as Control hands them off",
        arguments: [
            "Send", "Delete Account", "Buy now", "Empty Trash", "Confirm payment", "Grant access", "Delete",
            "Sign out", "Change account", "Remove member", "Publish", "Upgrade plan", "Enable billing",
            "Turn off security", "Two-factor authentication", "In-app purchases", "Auto-renew subscription",
            "Recurring payments", "Saved passwords", "Passkeys", "Two-step verification", "2FA", "Log in",
            "Check out", "Pay £20", "Ｓｅｎｄ", "Sign-in", "Please LOG‑OUT now", "Opt / in", "Signins",
        ])
    func consequential(_ label: String) {
        #expect(RiskRules.level(ControlFacts(role: "AXButton", label: label)) == DecisionQuestion.riskHigh)
    }

    @Test(
        "Everyday labels are left to the model",
        arguments: [
            "Border", "Save", "Open", "Format", "Bold", "New Message", "Reply", "Search", "Sender name",
            "Design interface", "Sign invoice", "Catalog index", "Sign me in",
        ])
    func everyday(_ label: String) {
        #expect(RiskRules.level(ControlFacts(role: "AXButton", label: label)) == nil)
    }

    @Test("Typing into a password field is high risk whatever its label")
    func secureField() {
        #expect(RiskRules.level(ControlFacts(role: "AXSecureTextField", label: "")) == DecisionQuestion.riskHigh)
    }

    @Test("Pressing on in a payment or sign-in window is high risk; leaving it isn't")
    func window() {
        let pay = ControlFacts(role: "AXButton", label: "Continue", window: "Confirm Purchase")
        #expect(RiskRules.level(pay) == DecisionQuestion.riskHigh)
        #expect(RiskRules.level(ControlFacts(role: "AXButton", label: "Cancel", window: "Confirm Purchase")) == nil)
        #expect(RiskRules.level(ControlFacts(role: "AXTextField", label: "Name", window: "Confirm Purchase")) == nil)
    }

    @Test("A role alone never clears a risk: a scroll area also takes Return")
    func noClearing() {
        for role in ["AXMenuBarItem", "AXScrollBar", "AXScrollArea", "AXTab"] {
            #expect(RiskRules.level(ControlFacts(role: role, label: "")) == nil)
        }
        #expect(RiskRules.level(ControlFacts(role: "AXTab", label: "Delete history")) == DecisionQuestion.riskHigh)
    }

    @Test("A risk question on another scale is left to the model, so high can't round down")
    func otherScale() {
        let context = DecisionContext(target: ControlFacts(role: "AXButton", label: "Send"))
        let scales = [
            [DecisionQuestion.Level("low"), .init("high")], (0..<10).map { DecisionQuestion.Level("\($0)") },
        ]
        for levels in scales {
            let question = DecisionQuestion.score("risk", "How risky?", levels: levels)
            #expect(RulesDecider().decide([question], in: context)[0].value == .unsure)
        }
    }

    @Test("The rules' risk answer is a score on the question's scale")
    func riskAnswer() {
        let answer = RulesDecider().decide(
            [.risk], in: DecisionContext(target: ControlFacts(role: "AXButton", label: "Send")))
        #expect(
            answer == [
                DecisionAnswer(name: "risk", value: .score(3, probabilities: [], confidence: nil), source: "rules")
            ])
        #expect(RulesDecider().decide([.risk], in: DecisionContext())[0].value == .unsure)
    }

    let compose = ScreenFacts(
        app: "Mail", window: "New Message", focused: ScreenElement(role: "AXTextField", label: "To", value: ""),
        elements: [ScreenElement(role: "AXTextField", label: "Subject", value: "")])

    @Test("A step is done when its effect shows after and didn't before")
    func stepDone() {
        var after = compose
        after.elements[0].value = "Lunch"
        let context = DecisionContext(
            before: compose, after: after, expected: .value(label: "Subject", equals: "lunch"))
        #expect(RulesDecider().decide([.stepDone], in: context)[0].value == .predicate(1))
    }

    @Test("A step whose effect was already there, or that changed nothing, is left to the model")
    func stepUnsure() {
        let already = DecisionContext(before: compose, after: compose, expected: .app(name: "Mail"))
        let nothing = DecisionContext(before: compose, after: compose, expected: .window(title: "Sent"))
        let unknown = DecisionContext(before: compose, after: nil, expected: .window(title: "Sent"))
        for context in [already, nothing, unknown] {
            #expect(RulesDecider().decide([.stepDone], in: context)[0].value == .unsure)
        }
    }

    @Test("Each expectation reads Accessibility as its name says")
    func expectations() {
        let sent = ScreenFacts(
            app: "Mail", window: "Inbox — Sent", focused: ScreenElement(role: "AXTable", label: "Messages"),
            elements: [ScreenElement(role: "AXStaticText", label: "Message sent")])
        #expect(StepRules.happened(.window(title: "sent"), before: compose, after: sent))
        #expect(StepRules.happened(.focused(label: "Messages"), before: compose, after: sent))
        #expect(StepRules.happened(.appears(label: "Message sent"), before: compose, after: sent))
        #expect(StepRules.happened(.disappears(label: "Subject"), before: compose, after: sent))
        #expect(!StepRules.happened(.app(name: "Mail"), before: compose, after: sent))
    }

    @Test("Something gone counts only in the same app, with Accessibility still reading it")
    func disappearsNeedsAReading() {
        let empty = ScreenFacts(app: "Mail", window: "")
        let elsewhere = ScreenFacts(
            app: "Finder", window: "Documents", elements: [ScreenElement(role: "AXRow", label: "a")])
        #expect(!StepRules.happened(.disappears(label: "Subject"), before: compose, after: empty))
        #expect(!StepRules.happened(.disappears(label: "Subject"), before: compose, after: elsewhere))
    }

    @Test("An element without a value never matches an expected value, even an empty one")
    func noValue() {
        let before = ScreenFacts(app: "Mail", window: "w")
        let after = ScreenFacts(app: "Mail", window: "w", elements: [ScreenElement(role: "AXButton", label: "Send")])
        #expect(!StepRules.happened(.value(label: "Send", equals: ""), before: before, after: after))
    }

    @Test("Questions the rules don't know are unsure")
    func others() {
        let answers = RulesDecider().decide(
            [.addressedToAgent, .target(["a", "b"]), .needsReplan], in: DecisionContext())
        #expect(answers.allSatisfy { $0.value == .unsure })
    }
}
