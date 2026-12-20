#if DEBUG
    import Foundation
    import MorseContext
    import MorseModels

    import MorseDo

    /// The inbox hides the answer until Reply opens. The form can finish in a single turn.
    enum PlannerPage: Equatable {
        case inbox, form, workflow(PlannerWorkflow)

        var workflow: PlannerWorkflow? {
            if case .workflow(let flow) = self { return flow }
            return nil
        }

        var request: String {
            switch self {
            case .workflow(let flow): flow.request
            case .inbox:
                "Click Reply. Type just the restaurant name that appears above the message body into the reply. Do not send it."
            case .form:
                "Fill in the city with Albany and the state with New York. Do not submit."
            }
        }

        var keywords: [String] {
            if let workflow { return workflow.keywords }
            return self == .form ? ["albany", "new york", "submit"] : ["reply", "restaurant", "send"]
        }

        var initial: String {
            if workflow?.kind.multiApp == true { return "Finance queue — Test Mail" }
            return workflow != nil ? "Workspace — Test Mail" : self == .form ? "Address form" : "Lunch Friday"
        }
        var result: String {
            if let workflow { return "Draft: " + workflow.expected + " —" }
            return self == .form ? "Draft: Albany / New York —" : "Draft: Maple Bistro —"
        }

        func html(root: URL, dropSelection: Bool = false) throws -> String {
            if let flow = workflow {
                if flow.kind.multiApp {
                    return try String(contentsOf: root.appending(path: "evals/do/pages/ledger.html"), encoding: .utf8)
                        .replacingOccurrences(of: "__ORDERS__", with: String(flow.kind == .purchasing))
                        .replacingOccurrences(of: "__INDEX__", with: String(flow.index))
                }
                return try String(contentsOf: root.appending(path: "evals/do/pages/workflows.html"), encoding: .utf8)
                    .replacingOccurrences(of: "__TASK__", with: flow.kind.rawValue)
                    .replacingOccurrences(of: "__DROP_FIRST__", with: String(dropSelection))
                    .replacingOccurrences(of: "__INDEX__", with: String(flow.index))
            }
            if self == .inbox {
                return try String(contentsOf: root.appending(path: "evals/do/pages/email.html"), encoding: .utf8)
                    .replacingOccurrences(
                        of: "Reply to Ana", with: "<strong style='font-size:22px'>Restaurant: Maple Bistro</strong>")
            }
            return """
                <!doctype html><meta charset="utf-8"><title>Address form — Test Mail</title>
                <style>body{font:20px system-ui;margin:60px}input{font:inherit;display:block;margin:8px 0 24px}</style>
                <h1>Mailing address</h1>
                <label>City<input id="city" aria-label="City" autocomplete="off"></label>
                <label>State<input id="state" aria-label="State" autocomplete="off"></label>
                <script>
                document.oninput = () => {
                  document.title = 'Draft: ' + document.getElementById('city').value + ' / ' +
                    document.getElementById('state').value + ' — Test Mail';
                };
                </script>
                """
        }

        func verified(pid: Int32, settles: Int) -> Bool {
            guard ScreenReader.windowTitle(pid: pid)?.contains(result) == true else { return false }
            if self == .inbox { return settles > 0 && ScreenReader.focusedText(pid: pid) == "Maple Bistro" }
            return true
        }

        func allows(_ command: AgentCommand, on seen: Sight) -> Bool {
            switch command {
            case .typeInto(let n, "Albany"): seen.control(n)?.label == "City"
            case .typeInto(let n, "New York"): seen.control(n)?.label == "State"
            case .wait, .done, .say, .ask: true
            default: false
            }
        }
    }

    /// Local replay uses only the visible field numbers from the same prompt the real model sees.
    struct FormReplay: Planner {
        let split: Bool
        var provider: String { "Local" }
        var model: String { split ? "split" : "batch" }

        func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> {
            AsyncThrowingStream { output in
                let lines = turn.text.split(separator: "\n")
                for (field, value) in [("City", "Albany"), ("State", "New York")] {
                    guard
                        let line = lines.first(where: { $0.hasPrefix("#") && $0.contains("text field \"\(field)\"") }),
                        let id = line.split(separator: " ").first
                    else {
                        output.finish(throwing: StepRefusal("Missing test field"))
                        return
                    }
                    if line.contains(" = \"\(value)\"") { continue }
                    output.yield("type \(id) \"\(value)\"\n")
                    if split && field == "City" {
                        output.finish()
                        return
                    }
                }
                output.yield("done\n")
                output.finish()
            }
        }
    }

    struct MailWindow: WindowFinder {
        let target: CuaWindowRef
        func window(at point: CGPoint) -> CuaWindowRef? {
            MacWindows().window(at: point) == target ? target : nil
        }
        func topmost(at point: CGPoint) -> CuaWindowRef? { window(at: point) }
        func front(of pid: Int32) -> CuaWindowRef? {
            pid == target.pid && MacWindows().front(of: pid) == target ? target : nil
        }
    }

    struct MailExecutor: CommandExecutor {
        let target: CuaWindowRef
        let gate: GatedExecutor
        let scenario: PlannerPage
        var memo: FinanceMemo? = nil
        var clarification: ExpenseClarification? = nil
        let isLive = true
        let reachesBehind = true

        struct WindowUnavailable: Error {}

        @MainActor func check() async throws {
            if let memo, FrontApp.current()?.pid == memo.editor.pid {
                try memo.check()
                return
            }
            // AX can briefly lose the frame. Never send input or capture during a mismatch.
            let deadline = ContinuousClock.now + .milliseconds(500)
            while true {
                try Task.checkCancellation()
                guard FrontApp.current()?.pid == target.pid else {
                    throw StepRefusal("The disposable Chrome instance lost focus.")
                }
                if ScreenReader.windowFrame(pid: target.pid) == target.bounds, MacWindows().contains(target),
                    ScreenReader.windowTitle(pid: target.pid)?.contains("Test Mail") == true
                {
                    return
                }
                guard ContinuousClock.now < deadline else { throw WindowUnavailable() }
                try await Task.sleep(for: .milliseconds(40))  // timing-ok: bounded window identity poll
            }
        }

        func verifies(_ command: AgentCommand, on seen: Sight) -> Bool {
            gate.verifies(command, on: seen)
        }

        func prepare(_ seen: Sight) async { await gate.prepare(seen) }

        func perform(_ command: AgentCommand, on seen: Sight) async throws -> String {
            try await check()
            guard await FrontApp.current()?.pid == seen.pid else { throw AgentError.privateScreen }
            if let memo, case .open(.app(let app)) = command {
                return try await memo.activate(app, browser: target)
            }
            if let memo, seen.pid == memo.editor.pid {
                switch command {
                case .ask, .say, .done: return try await gate.perform(command, on: seen)
                default: throw StepRefusal("Read-only memo. Use open \"Google Chrome\" to return to the draft.")
                }
            }
            guard seen.pid == target.pid else { throw AgentError.privateScreen }
            if let flow = scenario.workflow {
                guard flow.allows(command, on: seen) else {
                    throw StepRefusal("Only use the visible test controls and numeric amounts.")
                }
                let effect: String
                do { effect = try await gate.perform(command, on: seen) } catch let refusal as StepRefusal {
                    if refusal.inputPosted { clarification?.edited("unverified") }
                    throw refusal
                }
                // Only successful digit-only edits allowed by the synthetic ledger above.
                if flow.kind.multiApp {
                    switch command {
                    case .typeInto(let id, let digits):
                        let label = seen.control(id)?.label ?? "focused"
                        clarification?.edited(label)
                        print("ENTRY,\(label),\(digits)")
                    case .type(let digits):
                        clarification?.edited("focused")
                        print("ENTRY,focused,\(digits)")
                    default: break
                    }
                }
                return effect
            }
            if scenario == .form {
                guard scenario.allows(command, on: seen) else { throw StepRefusal("Only fill the two test fields.") }
                return try await gate.perform(command, on: seen)
            }
            let refused = StepRefusal("Only open Reply and draft the restaurant name in the test window.")
            switch command {
            case .pressControl(let n), .focus(let n):
                guard let label = seen.control(n)?.label, ["Reply", "Message body"].contains(label) else {
                    throw refused
                }
            case .click(let pixel, .left, 1):
                guard let point = seen.geometry?.point(pixel),
                    seen.controls.contains(where: {
                        ($0.label == "Reply" || $0.label == "Message body") && $0.frame.contains(point)
                    })
                else { throw refused }
            case .typeInto(let n, "Maple Bistro"):
                guard seen.control(n)?.label == "Message body" else { throw refused }
            case .type("Maple Bistro"):
                guard seen.window?.contains("Draft:") == true, ScreenReader.focusedText(pid: target.pid) == "" else {
                    throw refused
                }
            case .wait, .done, .say, .ask: break
            default: throw refused
            }
            return try await gate.perform(command, on: seen)
        }
    }
#endif
