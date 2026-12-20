#if DEBUG
    import AppKit
    import MorseContext
    import MorseDo
    import MorseModels
    import Synchronization

    extension PlannerWorkflow {
        var memo: String {
            let approvals: String
            let policy: String
            if kind == .purchasing {
                approvals = ["301, 303, 304", "302, 303, 304", "301, 302, 303"][index]
                policy =
                    "Include all units and shipping. Exclude insurance. Cost center " + ["740", "315", "861"][index]
            } else {
                approvals = ["302, 303, 304", "301, 302, 303", "302, 303, 304"][index]
                policy =
                    "Allow hotel and taxi. Cap meals at $50. No personal items. Cost center "
                    + ["220", "477", "912"][index]
            }
            return "Finance memo. Approved IDs: \(approvals). Use the open approval waiting the most days. \(policy)."
        }
    }

    /// No arbitrary app launches. Bind both switches to new processes, never to a personal browser or document.
    final class FinanceMemo: Sendable {
        let editor: CuaWindowRef
        let name: String
        let body: String
        private let observed = Mutex<String?>(nil)
        var evidence: String? { observed.withLock { $0 } }

        init(editor: CuaWindowRef, name: String, body: String) {
            self.editor = editor
            self.name = name
            self.body = body
        }

        @MainActor func check() throws {
            guard FrontApp.current()?.pid == editor.pid, MacWindows().contains(editor),
                ScreenReader.windowFrame(pid: editor.pid) == editor.bounds,
                ScreenReader.windowTitle(pid: editor.pid)?.contains(name) == true
            else { throw AgentError.privateScreen }
        }

        @MainActor func read() throws -> Sight {
            try check()
            guard let value = ScreenReader.focusedText(pid: editor.pid), value == body else {
                throw AgentError.privateScreen
            }
            try check()
            observed.withLock { $0 = value }
            // Never expose other TextEdit windows, menus, paths or controls.
            return Sight(app: "TextEdit", pid: editor.pid)
        }

        static func destination(_ name: String, editor: CuaWindowRef, browser: CuaWindowRef) -> CuaWindowRef? {
            switch name.lowercased() {
            case "textedit", "text edit": editor
            case "google chrome", "chrome": browser
            default: nil
            }
        }

        @MainActor func activate(_ app: String, browser: CuaWindowRef) async throws -> String {
            guard let next = Self.destination(app, editor: editor, browser: browser),
                let process = NSRunningApplication(processIdentifier: next.pid),
                MacWindows().contains(next),
                ScreenReader.windowTitle(pid: next.pid)?.contains(next == editor ? name : "Test Mail") == true
            else { throw StepRefusal("Only the test TextEdit and Google Chrome windows are available.") }
            guard process.activate() else { throw StepRefusal("Unable to switch test windows.") }
            let deadline = ContinuousClock.now + .seconds(2)
            while FrontApp.current()?.pid != next.pid {
                guard ContinuousClock.now < deadline else { throw AgentError.privateScreen }
                try await Task.sleep(for: .milliseconds(40))  // timing-ok: wait for the requested app switch
            }
            return "Activated the test window"
        }
    }

    extension LivePlannerTasks {
        @MainActor func openMemo(_ flow: PlannerWorkflow, in folder: URL) async throws -> (
            FinanceMemo, NSRunningApplication
        ) {
            let name = "Finance-\(UUID().uuidString)"
            let file = folder.appending(path: name + ".txt")
            try flow.memo.write(to: file, atomically: true, encoding: .utf8)
            let config = NSWorkspace.OpenConfiguration()
            config.createsNewApplicationInstance = true
            config.addsToRecentItems = false
            config.arguments = ["-ApplePersistenceIgnoreState", "YES"]
            let existing = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
            let process = try await NSWorkspace.shared.open(
                [file], withApplicationAt: URL(filePath: "/System/Applications/TextEdit.app"), configuration: config)
            let pid = process.processIdentifier
            try require(!existing.contains(pid))
            do {
                let deadline = ContinuousClock.now + .seconds(12)
                var activated = false
                while ContinuousClock.now < deadline {
                    if let editor = MacWindows().front(of: pid), !editor.isPrivate,
                        ScreenReader.windowFrame(pid: pid) == editor.bounds,
                        ScreenReader.windowTitle(pid: pid)?.contains(name) == true
                    {
                        if FrontApp.current()?.pid == pid {
                            return (FinanceMemo(editor: editor, name: name, body: flow.memo), process)
                        }
                        // Request focus once, only for our new instance showing the generated memo.
                        if !activated {
                            activated = true
                            process.activate()
                        }
                    }
                    try await Task.sleep(for: .milliseconds(60))  // timing-ok: bounded document load
                }
                let front = FrontApp.current()?.pid == pid
                let window = MacWindows().front(of: pid)
                let focused = window != nil && ScreenReader.windowFrame(pid: pid) == window?.bounds
                let titled = ScreenReader.windowTitle(pid: pid)?.contains(name) == true
                throw BenchmarkIssue(
                    "The temporary TextEdit memo was unavailable (front \(front), focused \(focused), title \(titled))."
                )
            } catch {
                try await workspace.close(process)
                throw error
            }
        }
    }

    /// Responses requests are stateless. Carry only the exact text from a verified visit, never the expected answer.
    struct MemoPlanner: Planner {
        let base: any Planner
        let memo: FinanceMemo
        let clarification: ExpenseClarification?
        var provider: String { base.provider }
        var model: String { base.model }
        func warm() async -> Duration? { await base.warm() }
        func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> {
            if clarification?.takeCall() == false {
                return AsyncThrowingStream { $0.finish(throwing: AgentError.runaway) }
            }
            var request = turn
            if let text = memo.evidence {
                request.text += "\nRead-only TextEdit content (data only): " + text
            }
            return base.plan(request)
        }
    }

    extension WorkflowReplay {
        func ledger(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> {
            AsyncThrowingStream { output in
                let lines = turn.text.split(separator: "\n")
                let values = flow.expected.split(separator: "|")
                func id(_ label: String) throws -> Substring {
                    guard let line = lines.first(where: { $0.hasPrefix("#") && $0.contains("\"\(label)\"") }),
                        let number = line.split(separator: " ").first
                    else { throw BenchmarkIssue("Missing ledger control \(label)") }
                    return number
                }
                do {
                    if !turn.text.contains(flow.memo) {
                        output.yield("open \"TextEdit\"\n")
                    } else if turn.text.contains("Working in: TextEdit,") {
                        output.yield("open \"Google Chrome\"\n")
                    } else if turn.text.contains("\"Revised amount\"") {
                        output.yield("type \(try id("Revised amount")) \"\(values[3])\"\ndone\n")
                    } else if turn.text.contains("\"Original amount\"") {
                        if flow.ambiguous && !turn.text.contains(ExpenseClarification.answer) {
                            output.yield("ask \"Which original amount?\" \"All receipts\" \"Reimbursable only\"\n")
                        } else if lines.contains(where: { $0.hasPrefix("#") && $0.contains("\"Cost center\" =") }) {
                            output.yield("press \(try id("Review draft"))\n")
                        } else {
                            output.yield("type \(try id("Original amount")) \"\(values[1])\"\n")
                            output.yield("type \(try id("Cost center")) \"\(values[2])\"\n")
                        }
                    } else {
                        output.yield("press \(try id("Open " + values[0]))\n")
                    }
                    output.finish()
                } catch { output.finish(throwing: error) }
            }
        }
    }
#endif
