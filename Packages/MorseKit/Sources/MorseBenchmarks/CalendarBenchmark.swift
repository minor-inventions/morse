#if DEBUG
    import AppKit
    import MorseCalendar
    import MorseContext
    import MorseCore
    import MorseDo
    import MorseModels
    import RegexBuilder
    import ScreenCaptureKit
    import Synchronization

    /// `just planner-calendar`: the same calendar questions answered two ways with Morse Dev's
    /// own ChatGPT planner. `app`: through `calendar find` on a calendar held in memory (no
    /// real calendar is read and no picture goes online). `screen`: the screen loop on a
    /// disposable Chrome page that shows the same events as a day view starting today, so the
    /// planner pages to the day itself. Only that page's window is captured for the planner.
    @MainActor final class CalendarBenchmark {
        static let header = "CAL,round,arm,task,end_ms,model_calls,ok,model,outcome"
        var failures = 0
        let workspace = BenchmarkWorkspace()

        func run(runs: Int) async throws {
            let (providers, account, variants) = try LivePlannerTasks().connection()
            let variant = try require(variants.first)
            let planner = variant.planner(providers, account: account)
            let fixture = try CalendarFixture(now: Date(), calendar: .autoupdatingCurrent)
            try workspace.create()
            defer { workspace.remove() }
            print(Self.header)
            for round in 1...runs {
                for task in fixture.tasks {
                    try await app(round, task, fixture: fixture, planner: planner)
                    if task.changed != nil { continue }
                    // The screen loop needs the Mac unlocked, with the page able to come forward.
                    guard FrontApp.current()?.bundleID != "com.apple.loginwindow" else {
                        print("CAL,\(round),screen,\(task.id),,,,\(planner.model),locked")
                        continue
                    }
                    try await screen(round, task, fixture: fixture, planner: planner)
                }
            }
        }

        private func app(_ round: Int, _ task: CalendarFixture.Task, fixture: CalendarFixture, planner: any Planner)
            async throws
        {
            let desk = CalendarDesk(store: fixture.store, dates: { CalendarDates() })
            let run = AgentRun(
                task: task.say, planner: planner, observer: Unseen(), executor: DeskExecutor(desk: desk), turns: 4)
            try await measure(round, "app", task, run) { fixture.store.events.withLock { $0 } }
            // "Undo that" takes it back on the Mac, with no model call.
            if task.changed != nil {
                let undo = AgentRun(
                    task: "undo that", planner: planner, observer: Unseen(), executor: DeskExecutor(desk: desk))
                let calls = Mutex(0)
                let started = ContinuousClock.now
                _ = try await undo.run { if case .requested = $0 { calls.withLock { $0 += 1 } } }
                let took = Int(((ContinuousClock.now - started) / .milliseconds(1)).rounded())
                let restored = fixture.store.events.withLock { $0.count } == fixture.events.count
                // UNDO,round,task,ms,model_calls,restored
                print("UNDO,\(round),\(task.id),\(took),\(calls.withLock { $0 }),\(restored)")
                if !restored { failures += 1 }
            }
        }

        private func screen(_ round: Int, _ task: CalendarFixture.Task, fixture: CalendarFixture, planner: any Planner)
            async throws
        {
            let page = workspace.folder.appending(path: "calendar-\(round)-\(task.id).html")
            try fixture.html.write(to: page, atomically: true, encoding: .utf8)
            let chrome = try await LivePlannerTasks().launch(page: page, folder: workspace.folder)
            do {
                let target = try await window(of: chrome.processIdentifier)
                let input = CuaInput(helper: CuaHelper.bundled, windows: MailWindow(target: target))
                let gate = GatedExecutor.onMac(input: input, decider: nil, confirm: { _ in false }, say: { _ in })
                let run = AgentRun(
                    task: task.say, planner: planner, observer: PageObserver(target: target), executor: gate, turns: 6)
                do { try await measure(round, "screen", task, run) } catch {
                    await input.stop()
                    throw error
                }
                await input.stop()
            } catch {
                try await workspace.close(chrome)
                throw error
            }
            try await workspace.close(chrome)
        }

        private func measure(
            _ round: Int, _ arm: String, _ task: CalendarFixture.Task, _ run: AgentRun,
            events: () -> [CalendarEvent] = { [] }
        ) async throws {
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
                // What the user hears: every say line, then the summary.
                case .done(let summary): answer = (said.withLock { $0 } + [summary ?? ""]).joined(separator: " ")
                case .asked: outcome = "asked"
                case .outOfTurns: outcome = "outOfTurns"
                }
            } catch let error as AgentError {
                outcome = error.name
            } catch let refusal as StepRefusal {
                outcome = "refused"
                print("Refused:", refusal.reason)
            }
            let end = Int(((ContinuousClock.now - started) / .milliseconds(1)).rounded())
            let ok = outcome == "done" && task.check(answer) && (task.changed?(events()) ?? true)
            if !ok { failures += 1 }
            let model = run.planner?.model ?? ""
            print("CAL,\(round),\(arm),\(task.id),\(end),\(calls.withLock { $0 }),\(ok),\(model),\(outcome)")
            // The fixture's own made-up events: nothing of the user's.
            print("ANSWER,\(round),\(arm),\(task.id),\(answer.replacingOccurrences(of: "\n", with: " "))")
            fflush(nil)
        }

        /// The page's window, once Chrome shows it in front with a stable frame.
        private func window(of pid: Int32) async throws -> CuaWindowRef {
            let deadline = ContinuousClock.now + .seconds(15)
            var previous: CuaWindowRef?
            // Morse Dev runs without a Dock icon: hand the front to the page explicitly.
            NSApp.activate()
            while ContinuousClock.now < deadline {
                if FrontApp.current()?.pid != pid {
                    NSRunningApplication(processIdentifier: pid)?.activate()
                }
                if FrontApp.current()?.pid == pid,
                    ScreenReader.windowTitle(pid: pid)?.contains("Test Calendar") == true,
                    let window = MacWindows().front(of: pid), !window.isPrivate,
                    window.bounds == ScreenReader.windowFrame(pid: pid)
                {
                    if window == previous { return window }
                    previous = window
                } else {
                    previous = nil
                }
                try await Task.sleep(for: .milliseconds(100))  // timing-ok: bounded launch poll
            }
            let front = FrontApp.current()?.pid == pid
            let titled = ScreenReader.windowTitle(pid: pid) ?? "none"
            let listed = MacWindows().front(of: pid) != nil
            throw BenchmarkIssue(
                "The calendar test page was not ready: front \(front) (\(FrontApp.current()?.name ?? "?")), title \(titled), listed \(listed)."
            )
        }
    }

    /// Answers `calendar` lines from the desk; refuses input, so the app arm never touches the screen.
    struct DeskExecutor: CommandExecutor {
        let desk: CalendarDesk
        var isLive: Bool { true }
        var calendar: CalendarDesk? { desk }

        func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
            switch command {
            case .calendar(let step): return try await desk.perform(step, say: { _ in })
            case .say, .done, .ask, .wait: return "ok"
            default: throw StepRefusal("this benchmark answers from the calendar only")
            }
        }
    }

    /// No screen for the app arm: a look that sees an app in front and nothing else.
    struct Unseen: Observer {
        func observe() async throws -> Sight { Sight(app: "Finder") }
    }

    /// The page alone: Morse's own look for the controls, and a picture of only its window.
    final class PageObserver: Observer {
        let target: CuaWindowRef
        /// What the window's title has to name; nil takes the target window as it is.
        let title: String?
        let mac = MacObserver(watchWindows: false)

        init(target: CuaWindowRef, title: String? = "Test Calendar") {
            self.target = target
            self.title = title
        }

        func check() async throws {
            guard await FrontApp.current()?.pid == target.pid else { throw AgentError.privateScreen }
        }

        func observe() async throws -> Sight {
            try await check()
            var seen = try await mac.observe()
            guard seen.pid == target.pid, title.map({ seen.window?.contains($0) == true }) ?? true else {
                throw AgentError.privateScreen
            }
            seen.picture = try await picture()
            return seen
        }

        func settle(after seen: Sight) async {
            try? await Task.sleep(for: .milliseconds(300))  // timing-ok: the page redraws at once
        }

        private func picture() async throws -> Sight.Picture {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard
                let window = content.windows.first(where: {
                    $0.windowID == target.id && $0.owningApplication?.processID == target.pid
                }), let display = content.displays.first(where: { $0.frame.contains(target.bounds) })
            else { throw AgentError.privateScreen }
            let scale = min(1, Double(ScreenFrame.longestSide) / max(display.frame.width, display.frame.height))
            let config = SCStreamConfiguration()
            config.width = Int((display.frame.width * scale).rounded())
            config.height = Int((display.frame.height * scale).rounded())
            config.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(
                contentFilter: SCContentFilter(display: display, including: [window]), configuration: config)
            guard
                let jpeg = NSBitmapImageRep(cgImage: image).representation(
                    using: .jpeg, properties: [.compressionFactor: 0.7])
            else { throw AgentError.privateScreen }
            return Sight.Picture(
                jpeg: jpeg,
                geometry: FrameGeometry(
                    pixels: CGSize(width: image.width, height: image.height), display: display.frame))
        }
    }

    /// Made-up events for tomorrow and the day after, the questions about them, and what a
    /// right answer has to name.
    struct CalendarFixture {
        struct Task {
            let id: String
            let say: String
            let check: @Sendable (String) -> Bool
            /// For a change: whether the calendar holds it afterwards. No screen arm.
            var changed: (@Sendable ([CalendarEvent]) -> Bool)? = nil
        }

        let events: [CalendarEvent]
        let tasks: [Task]
        let html: String
        let store: FixtureCalendar

        init(now: Date, calendar: Calendar) throws {
            let today = calendar.startOfDay(for: now)
            let tomorrow = try require(calendar.date(byAdding: .day, value: 1, to: today))
            // The free-time question names the weekday after tomorrow, so the two never share a day.
            let dayAfter = try require(calendar.date(byAdding: .day, value: 2, to: today))
            let weekday = calendar.weekdaySymbols[calendar.component(.weekday, from: dayAfter) - 1]
            func at(_ day: Date, _ hour: Int, _ minute: Int) -> Date {
                calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
            }
            events = [
                CalendarEvent(
                    id: "1", title: "Dentist", start: at(tomorrow, 9, 0), end: at(tomorrow, 9, 45), calendar: "Home"),
                CalendarEvent(
                    id: "2", title: "Lunch with Ari", start: at(tomorrow, 12, 30), end: at(tomorrow, 13, 30),
                    calendar: "Home"),
                CalendarEvent(
                    id: "3", title: "Team sync", start: at(tomorrow, 16, 0), end: at(tomorrow, 16, 30), calendar: "Work"
                ),
                CalendarEvent(
                    id: "4", title: "Standup", start: at(dayAfter, 9, 30), end: at(dayAfter, 10, 0), calendar: "Work"),
                CalendarEvent(
                    id: "5", title: "Design review", start: at(dayAfter, 15, 0), end: at(dayAfter, 16, 0),
                    calendar: "Work"),
            ]
            store = FixtureCalendar(events)
            var tasks = [
                Task(id: "cal-tomorrow", say: "what's on my calendar tomorrow") { answer in
                    let lower = answer.lowercased()
                    return ["dentist", "lunch", "sync"].allSatisfy { lower.contains($0) }
                },
                Task(id: "cal-free", say: "when am I free on \(weekday)") { answer in
                    Self.namesFreeTime(answer)
                },
            ]
            let weekdayStart = try require(calendar.date(bySettingHour: 11, minute: 0, second: 0, of: dayAfter))
            tasks.append(
                Task(
                    id: "cal-add", say: "put a dentist follow-up on my calendar on \(weekday) at 11",
                    check: { $0.lowercased().contains("dentist") },
                    changed: { events in
                        events.contains {
                            $0.title.lowercased().contains("dentist") && $0.start == weekdayStart
                                && $0.end == weekdayStart.addingTimeInterval(3600) && $0.others == 0
                        }
                    }))
            self.tasks = tasks
            html = Self.page(events, today: today, calendar: calendar)
        }

        /// Free 10 to 3, and from 4: both gaps said as gaps, by either clock. The same hours in
        /// "you're busy 9:30 to 10 and 3 to 4" don't count.
        static func namesFreeTime(_ answer: String) -> Bool {
            let text = answer.lowercased().replacingOccurrences(of: "a.m.", with: "am")
                .replacingOccurrences(of: "p.m.", with: "pm").replacingOccurrences(of: "’", with: "'")
            guard !text.contains(/\b(?:no|not|isn't|aren't|don't have any)\s+(?:any\s+)?free\b/) else { return false }
            let join = /\s*(?:to|until|till|through|and|-|–|—)\s*/
            let ten = /\b10(?::00)?\s*(?:am)?/
            let three = /(?:3(?::00)?\s*(?:pm)?|15:00)(?![:\d])/
            let four = /(?:\b4(?::00)?\s*(?:pm)?|\b16:00)/
            let midday = Regex {
                ten; join; three
            }
            let evening = Regex {
                ChoiceOf {
                    Regex {
                        /\b(?:after|from|past)\s+/; four; /(?![:\d])/
                    }
                    Regex {
                        four; join; /(?:8(?::00)?\s*(?:pm)?|20:00)(?![:\d])/
                    }
                    Regex {
                        four; /\s*(?:onwards?|on)\b/
                    }
                }
            }
            // "Busy from 10 to 3" isn't free time: such a clause doesn't count.
            let clauses = text.split(whereSeparator: { ".;\n".contains($0) }).filter {
                !$0.contains(/\b(?:busy|booked)\b/) || $0.contains(/\bfree\b/)
            }
            return clauses.contains { $0.contains(midday) } && clauses.contains { $0.contains(evening) }
        }

        /// A day view that starts today, with Previous day and Next day buttons.
        static func page(_ events: [CalendarEvent], today: Date, calendar: Calendar) -> String {
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.locale = Locale(identifier: "en_US")
            formatter.dateFormat = "HH:mm"
            let days = (0..<7).map { offset -> String in
                let day = calendar.date(byAdding: .day, value: offset, to: today) ?? today
                let items = events.filter { calendar.isDate($0.start, inSameDayAs: day) }.map {
                    "<li>\(formatter.string(from: $0.start))–\(formatter.string(from: $0.end)) \($0.title)</li>"
                }
                let name = DateFormatter.localizedString(from: day, dateStyle: .full, timeStyle: .none)
                return "{name: \"\(name)\", items: \"\(items.joined())\"}"
            }
            return """
                <!doctype html><html><head><meta charset="utf-8"><title>Test Calendar</title>
                <style>body{font:16px -apple-system;margin:24px}li{margin:8px 0}button{font-size:15px;margin-right:8px}</style>
                </head><body><h1 id="day"></h1><button onclick="go(-1)">Previous day</button>
                <button onclick="go(1)">Next day</button><ul id="list"></ul><p id="none"></p>
                <script>const days=[\(days.joined(separator: ","))];let i=0;
                function go(d){i=Math.max(0,Math.min(days.length-1,i+d));draw()}
                function draw(){const day=days[i];document.getElementById('day').textContent=day.name;
                document.title='Test Calendar · '+day.name;document.getElementById('list').innerHTML=day.items;
                document.getElementById('none').textContent=day.items?'':'No events.'}draw()</script></body></html>
                """
        }
    }

    /// The fixture's events in memory, with access already given.
    final class FixtureCalendar: CalendarStore {
        let events: Mutex<[CalendarEvent]>
        init(_ events: [CalendarEvent]) { self.events = Mutex(events) }
        func access() async -> CalendarAccess { .full }
        func requestAccess() async -> Bool { true }
        func events(in interval: DateInterval) async throws -> [CalendarEvent] {
            events.withLock { $0.filter { $0.end > interval.start && $0.start < interval.end } }
        }
        func add(_ event: NewEvent) async throws -> CalendarEvent {
            let saved = CalendarEvent(
                id: UUID().uuidString, title: event.title, start: event.start, end: event.end, allDay: event.allDay,
                calendar: "Home")
            events.withLock { $0.append(saved) }
            return saved
        }
        func current(_ event: CalendarEvent) async throws -> CalendarEvent? {
            events.withLock { $0.first { $0.id == event.id && $0.start == event.start } }
        }
        func move(_ event: CalendarEvent, start: Date, end: Date, allDay: Bool) async throws -> CalendarEvent {
            try events.withLock {
                guard let index = $0.firstIndex(where: { $0.id == event.id && $0.start == event.start }) else {
                    throw CalendarError.missing
                }
                guard $0[index] == event else { throw CalendarError.changed }
                $0[index].start = start
                $0[index].end = end
                $0[index].allDay = allDay
                return $0[index]
            }
        }
        func remove(_ event: CalendarEvent) async throws {
            try events.withLock {
                guard let index = $0.firstIndex(of: event) else { throw CalendarError.changed }
                $0.remove(at: index)
            }
        }
    }
#endif
