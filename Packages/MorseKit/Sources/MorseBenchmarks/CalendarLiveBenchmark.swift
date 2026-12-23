#if DEBUG
    import AppKit
    import ApplicationServices
    import EventKit
    import MorseCalendar
    import MorseContext
    import MorseCore
    import MorseDo
    import MorseModels
    import Synchronization

    /// The event id the desk handed to Calendar.
    final class Opened: Sendable { let id = Mutex<String?>(nil) }

    /// `just planner-calendar-live`: the calendar tasks on this Mac's real calendars, through
    /// `calendar` lines and through the screen loop in the Calendar app, with Morse Dev's
    /// ChatGPT planner. It prints timings, model calls and pass or fail only: no event text.
    /// Its own test events are titled "Morse test …" and taken back (undo, or removed by id if
    /// undo failed). Nothing that was there before the run is changed or removed.
    @MainActor final class CalendarLiveBenchmark {
        static let header = "LIVE,round,arm,task,end_ms,model_calls,ok,outcome"
        static let marker = "morse test"
        var failures = 0
        let calendar = Calendar.autoupdatingCurrent
        var ek = EKEventStore()

        func run(runs: Int) async throws {
            let (providers, account, variants) = try LivePlannerTasks().connection()
            let planner = try require(variants.first).planner(providers, account: account)
            try await ask()
            ek = EKEventStore()
            // How many calendars EventKit sees, by kind of source only: no names or addresses.
            let kinds = Dictionary(grouping: ek.calendars(for: .event)) { calendar -> String in
                let source = calendar.source.title.lowercased()
                switch calendar.source.sourceType {
                case .calDAV where source.contains("icloud"): return "iCloud"
                case .calDAV where source.contains("google") || source.contains("gmail"): return "Google"
                case .calDAV: return "otherCalDAV"
                case .exchange: return "Exchange"
                case .local: return "onThisMac"
                case .subscribed: return "subscribed"
                case .birthdays: return "birthdays"
                default: return "other"
                }
            }
            print("SOURCES," + kinds.keys.sorted().map { "\($0)=\(kinds[$0]?.count ?? 0)" }.joined(separator: ","))
            let today = calendar.startOfDay(for: Date())
            let tomorrow = try require(calendar.date(byAdding: .day, value: 1, to: today))
            let dayAfter = try require(calendar.date(byAdding: .day, value: 2, to: today))
            let weekday = calendar.weekdaySymbols[calendar.component(.weekday, from: dayAfter) - 1]
            let before = snapshot()
            // Anything already titled "Morse test" is the user's: never removed.
            let earlier = Set(
                (0..<3).flatMap { offset in
                    tests(on: calendar.date(byAdding: .day, value: offset, to: today) ?? today).compactMap(
                        \.eventIdentifier)
                })
            print(Self.header)
            for round in 1...runs {
                try await app(round, "cal-tomorrow", "what's on my calendar tomorrow") { self.lists(tomorrow, $0) }
                try await app(round, "cal-free", "when am I free on \(weekday)") { self.frees(dayAfter, $0) }
            }
            let hours = [11, 12, 13, 14, 15]
            for round in 1...runs {
                try await add(round, on: dayAfter, weekday: weekday, hour: hours[(round - 1) % hours.count])
            }
            print(Self.header)
            for round in 1...min(runs, 3) {
                try await screen(round, "cal-tomorrow", "what's on my calendar tomorrow", planner) {
                    self.lists(tomorrow, $0)
                }
                try await screen(round, "cal-free", "when am I free on \(weekday)", planner) {
                    self.frees(dayAfter, $0)
                }
                let start = try require(calendar.date(bySettingHour: 11, minute: 0, second: 0, of: dayAfter))
                try await screen(
                    round, "cal-add", "put Morse test screen on my calendar on \(weekday) at 11", planner,
                    confirms: true
                ) { _ in
                    self.ek.reset()
                    return self.tests(on: dayAfter).contains { $0.startDate == start }
                }
                cleanUp(on: dayAfter, keeping: earlier)
            }
            cleanUp(on: dayAfter, keeping: earlier)
            let untouched = snapshot() == before
            print("UNTOUCHED,\(untouched)")
            if !untouched { failures += 1 }

            func app(_ round: Int, _ id: String, _ say: String, check: @escaping (String) -> Bool) async throws {
                let desk = CalendarDesk()
                let run = AgentRun(
                    task: say, planner: planner, observer: Unseen(),
                    executor: DeskExecutor(desk: desk), turns: 4)
                _ = try await measure(round, "app", id, run, check: check)
            }
        }

        /// The prompt macOS shows once, asked the way Do it asks: the desk says why, then asks.
        private func ask() async throws {
            let desk = CalendarDesk()
            print("ACCESS,status,\(EKEventStore.authorizationStatus(for: .event).rawValue)")
            fflush(nil)
            let started = ContinuousClock.now
            do {
                _ = try await desk.perform(.find("today")) { line in
                    print("ACCESS,prompt-open,\(line)")
                    fflush(nil)
                }
            } catch {
                print("ACCESS,refused")
                throw BenchmarkIssue("Calendar access was not given.")
            }
            print("ACCESS,granted,\(Int(((ContinuousClock.now - started) / .milliseconds(1)).rounded()))")
            fflush(nil)
        }

        /// One add, checked in EventKit, a `calendar show` of it on the first round, then undo.
        private func add(_ round: Int, on day: Date, weekday: String, hour: Int) async throws {
            let (providers, account, variants) = try LivePlannerTasks().connection()
            let planner = try require(variants.first).planner(providers, account: account)
            let opened = Opened()
            let desk = CalendarDesk(open: { id in
                opened.id.withLock { $0 = id }
                return await CalendarDesk.openInCalendar(id)
            })
            let executor = DeskExecutor(desk: desk)
            let start = try require(calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day))
            let title = "Morse test \(round)"
            let spoken = hour > 12 ? "\(hour - 12) pm" : hour == 12 ? "noon" : "\(hour) am"
            let run = AgentRun(
                task: "put \(title) on my calendar on \(weekday) at \(spoken)", planner: planner,
                observer: Unseen(), executor: executor, turns: 4)
            var added: EKEvent?
            _ = try await measure(round, "app", "cal-add", run) { _ in
                self.ek.reset()
                added = self.tests(on: day).first { $0.title.lowercased() == title.lowercased() }
                guard let event = added else { return false }
                let inDefault =
                    event.calendar.calendarIdentifier
                    == self.ek.defaultCalendarForNewEvents?
                    .calendarIdentifier
                print(
                    "ADDED,\(round),default_calendar,\(inDefault),one_hour,\(event.startDate == start && event.endDate == start.addingTimeInterval(3600)),no_invitees,\(event.attendees?.isEmpty ?? true)"
                )
                return inDefault && event.startDate == start && event.endDate == start.addingTimeInterval(3600)
                    && (event.attendees?.isEmpty ?? true)
            }
            if round == 1, let event = added { try await show(event, title: title, desk: desk, opened: opened) }
            let undo = AgentRun(
                task: "undo that", planner: planner, observer: Unseen(), executor: executor)
            let calls = Mutex(0)
            let started = ContinuousClock.now
            _ = try await undo.run { if case .requested = $0 { calls.withLock { $0 += 1 } } }
            let took = Int(((ContinuousClock.now - started) / .milliseconds(1)).rounded())
            ek.reset()
            let gone = !tests(on: day).contains { $0.title.lowercased() == title.lowercased() }
            print("UNDO,\(round),cal-add,\(took),\(calls.withLock { $0 }),\(gone)")
            if !gone { failures += 1 }
            fflush(nil)
        }

        /// `calendar show` through the planner: the right event handed to Calendar, which comes forward.
        private func show(_ event: EKEvent, title: String, desk: CalendarDesk, opened: Opened) async throws {
            let (providers, account, variants) = try LivePlannerTasks().connection()
            let planner = try require(variants.first).planner(providers, account: account)
            let run = AgentRun(
                task: "open \(title) in Calendar", planner: planner, observer: Unseen(),
                executor: DeskExecutor(desk: desk), turns: 4)
            _ = try await measure(1, "app", "cal-show", run) { _ in
                opened.id.withLock { $0 } == event.eventIdentifier
            }
            var front = false
            for _ in 0..<30 where !front {
                front = FrontApp.current()?.bundleID == "com.apple.iCal"
                try await Task.sleep(for: .milliseconds(100))  // timing-ok: bounded wait for Calendar
            }
            try await Task.sleep(for: .seconds(1))  // timing-ok: Calendar opens the event after it launches
            let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.iCal").first?
                .processIdentifier
            let app = pid.map(AXUIElementCreateApplication)
            let popover = app.map { Self.find($0, depth: 0) { role, _ in role == "AXPopover" } } ?? false
            // The test event's own title on Calendar's screen: it went to that day.
            let shown =
                app.map { Self.find($0, depth: 0) { _, text in text.lowercased().contains(title.lowercased()) } }
                ?? false
            print(
                "SHOW,id_handed_to_calendar,\(opened.id.withLock { $0 } == event.eventIdentifier),calendar_front,\(front),test_event_on_screen,\(shown),popover,\(popover)"
            )
            fflush(nil)
        }

        /// The task in the Calendar app, through the screen loop with no calendar lines.
        /// `confirms`: the add goes ahead when the gate asks, as it would after its countdown.
        private func screen(
            _ round: Int, _ id: String, _ say: String, _ planner: any Planner, confirms: Bool = false,
            check: @escaping (String) -> Bool
        ) async throws {
            let app = try await NSWorkspace.shared.openApplication(
                at: URL(filePath: "/System/Applications/Calendar.app"), configuration: NSWorkspace.OpenConfiguration())
            // Close what the last task left open (an event's editor or a popover), unsaved.
            for _ in 0..<3 { Self.key(0x35, flags: [], to: app.processIdentifier) }
            try await Task.sleep(for: .milliseconds(300))  // timing-ok: Calendar closes the popover
            let target: CuaWindowRef
            do { target = try await window(of: app) } catch {
                failures += 1
                print("LIVE,\(round),screen,\(id),,,false,noWindow")
                return
            }
            // Day view, today: the same start for each task.
            for key: CGKeyCode in [0x12, 0x11] { Self.key(key, flags: .maskCommand, to: app.processIdentifier) }
            try await Task.sleep(for: .milliseconds(500))  // timing-ok: Calendar redraws the day
            let input = CuaInput(helper: CuaHelper.bundled, windows: MailWindow(target: target))
            let gate = GatedExecutor.onMac(input: input, decider: nil, confirm: { _ in confirms }, say: { _ in })
            let run = AgentRun(
                task: say, planner: planner, observer: PageObserver(target: target, title: nil), executor: gate,
                turns: 10)
            do { _ = try await measure(round, "screen", id, run, check: check) } catch {
                await input.stop()
                throw error
            }
            await input.stop()
        }

        private func measure(
            _ round: Int, _ arm: String, _ task: String, _ run: AgentRun, check: (String) -> Bool
        ) async throws -> Bool {
            let calls = Mutex(0)
            let said = Mutex<[String]>([])
            let started = ContinuousClock.now
            var outcome = "done"
            var answer = ""
            do {
                let ending = try await run.run { event in
                    switch event {
                    case .requested: calls.withLock { $0 += 1 }
                    case .ran(.say(let words), _, _, _): said.withLock { $0.append(words) }
                    default: break
                    }
                }
                switch ending {
                case .done(let summary): answer = (said.withLock { $0 } + [summary ?? ""]).joined(separator: " ")
                // Only what kind of question: its words may name the user's events.
                case .asked(let question, _):
                    let lower = question.lowercased()
                    let kind =
                        lower.contains("which calendar")
                        ? "whichCalendar"
                        : ["confirm", "should i", "do you want", "want me to", "ok to", "okay to"].contains {
                            lower.contains($0)
                        }
                            ? "confirm"
                            : lower.contains("title") || lower.contains("name")
                                ? "title"
                                : lower.contains("how long") || lower.contains("duration") || lower.contains("end")
                                    ? "length"
                                    : "other"
                    outcome = "asked-\(kind)"
                case .outOfTurns: outcome = "outOfTurns"
                }
            } catch let error as AgentError {
                outcome = error.name
            } catch is StepRefusal {
                outcome = "refused"
            }
            let end = Int(((ContinuousClock.now - started) / .milliseconds(1)).rounded())
            let ok = outcome == "done" && check(answer)
            if !ok { failures += 1 }
            // The answer is the user's calendar: never printed.
            print("LIVE,\(round),\(arm),\(task),\(end),\(calls.withLock { $0 }),\(ok),\(outcome)")
            fflush(nil)
            return ok
        }

        /// Every event from yesterday to two weeks out, as id, times, calendar and a title hash.
        private func snapshot() -> Set<String> {
            ek.reset()
            let today = calendar.startOfDay(for: Date())
            let from = calendar.date(byAdding: .day, value: -1, to: today) ?? today
            let to = calendar.date(byAdding: .day, value: 14, to: today) ?? today
            return Set(
                ek.events(matching: ek.predicateForEvents(withStart: from, end: to, calendars: nil))
                    .filter { !($0.title ?? "").lowercased().hasPrefix(Self.marker) }
                    .map {
                        "\($0.eventIdentifier ?? "")|\($0.startDate.timeIntervalSince1970)|\($0.endDate.timeIntervalSince1970)|\($0.calendar.calendarIdentifier)|\(($0.title ?? "").hashValue)"
                    })
        }

        /// The run's own test events that undo didn't take back: new since the run began, titled "Morse test".
        private func cleanUp(on day: Date, keeping earlier: Set<String>) {
            ek.reset()
            var removed = 0
            for event in tests(on: day) where !earlier.contains(event.eventIdentifier ?? "") {
                guard (try? ek.remove(event, span: .thisEvent, commit: true)) != nil else { continue }
                removed += 1
            }
            print("CLEANED,\(removed)")
        }

        private func window(of app: NSRunningApplication) async throws -> CuaWindowRef {
            let pid = app.processIdentifier
            let deadline = ContinuousClock.now + .seconds(15)
            var previous: CuaWindowRef?
            while ContinuousClock.now < deadline {
                if FrontApp.current()?.pid != pid { app.activate() }
                if FrontApp.current()?.pid == pid, let window = MacWindows().front(of: pid), !window.isPrivate,
                    window.bounds == ScreenReader.windowFrame(pid: pid)
                {
                    if window == previous { return window }
                    previous = window
                } else {
                    previous = nil
                }
                try await Task.sleep(for: .milliseconds(100))  // timing-ok: bounded launch poll
            }
            throw BenchmarkIssue("Calendar's window did not come forward.")
        }

        private static func key(_ key: CGKeyCode, flags: CGEventFlags, to pid: pid_t) {
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down)
                event?.flags = flags
                event?.postToPid(pid)
            }
        }

        /// Whether an element in the tree has a role and text that match.
        private static func find(_ element: AXUIElement, depth: Int, _ match: (String, String) -> Bool) -> Bool {
            guard depth < 14 else { return false }
            func text(_ name: String) -> String {
                var value: CFTypeRef?
                guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return "" }
                return value as? String ?? ""
            }
            let words = [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute].map(text).joined(separator: " ")
            if match(text(kAXRoleAttribute), words) { return true }
            var children: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children) == .success,
                let list = children as? [AXUIElement]
            else { return false }
            return list.contains { find($0, depth: depth + 1, match) }
        }
    }
#endif
