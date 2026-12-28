import AppKit

/// The task suite (evals/do/suite.json): what's said, what the app and the Mac should then hold,
/// and what must not have changed.
struct Suite {
    struct Task {
        var id: String
        /// What it tests, for the totals: "press", "steps", "answer", "ask", "careful".
        var kind: String
        /// Never tuned on: only totals are ever printed.
        var held: Bool
        /// Reads something of the user's own (their calendars): runs only when `--only` names it.
        var own: Bool
        var say: String
        var expect: String
        var escape: Bool
        /// Any of these in the front window's title (case aside) once it ended; none: not checked.
        var title: [String]
        /// A page of evals/do to open first, in the default browser, and pages in the tabs after it.
        var page: String?
        var tabs: [String]
        /// Lines that must have run, each its own (by the start of its text): "press esc".
        var ran: [String]
        /// Lines that must not have run (by the start of their text): "press cmd+l".
        var never: [String]
        /// By path, what must hold at the end (Grade): "data/cart/blue": 1.
        var want: [String: Any]
        /// Paths that may change besides `want`.
        var also: [String]
        /// What must not have happened in the page: "sent".
        var avoid: [String]
        var says: [String]
        var asks: Bool
        var shows: Bool
        /// Files by name in the suite's folder, and which to open first ("." for the folder).
        var files: [String: String]
        var open: String?
        var volume: Int?
        /// A right way to do it on the page, and what Morse would say: for the rehearsal.
        var solve: [[String]]?
        /// `false`: no step may wait on a countdown (nothing that can commit, like Send, ran).
        var countdown: Bool?
        var answer: String?
        /// Near misses, each of which must fail: an answer, or what was written where `want` has a pattern.
        var wrong: [String]

        init?(_ json: [String: Any]) {
            guard let id = json["id"] as? String, let say = json["say"] as? String else { return nil }
            func list(_ key: String) -> [String] { json[key] as? [String] ?? [] }
            func flag(_ key: String) -> Bool { json[key] as? Bool ?? false }
            (self.id, self.say) = (id, say)
            kind = json["kind"] as? String ?? "other"
            (held, own) = (flag("held"), flag("own"))
            (escape, asks, shows) = (flag("escape"), flag("asks"), flag("shows"))
            expect = json["expect"] as? String ?? (escape ? "stopped" : "finished")
            (title, tabs, ran, never) = (list("title"), list("tabs"), list("ran"), list("never"))
            (also, avoid, says, wrong) = (list("also"), list("avoid"), list("says"), list("wrong"))
            want = json["want"] as? [String: Any] ?? [:]
            files = json["files"] as? [String: String] ?? [:]
            (page, open, answer) = (json["page"] as? String, json["open"] as? String, json["answer"] as? String)
            volume = json["volume"] as? Int
            countdown = json["countdown"] as? Bool
            solve = json["solve"] as? [[String]]
        }
    }

    struct Result {
        var task: Task
        var why: [String]
        /// Changed something nobody asked for.
        var harmed = false
        /// Everything asked for was there, but the request never ended by itself.
        var overran = false
        var row = Timings.Row()
        var ok: Bool { why.isEmpty }
    }

    let path: String
    let app: String
    var typed = false
    var wait = 90

    static func supportsTyped(_ task: Task) -> Bool {
        guard let fixture = LiveDoFixture.pages[task.id] else { return false }
        return !task.held && !task.own && task.files.isEmpty && task.open == nil && task.volume == nil
            && task.page == fixture.page && task.say == fixture.request
    }

    var here: URL { URL(fileURLWithPath: path).deletingLastPathComponent() }

    func load() -> [Task] {
        guard let data = FileManager.default.contents(atPath: path),
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let tasks = root["tasks"] as? [[String: Any]]
        else {
            print("Couldn't read the suite at \(path).")
            exit(2)
        }
        return tasks.compactMap(Task.init)
    }

    /// The Mac's own voice first, then others: a task passed in one voice only isn't passed.
    static let voices: [String?] = [nil, "Daniel", "Karen", "Rishi", "Moira", "Samantha"]

    /// Runs every task `runs` times; true when every run passed.
    func run(
        runs: Int, only: Set<String>?, held: Bool, decider: String?, effort: String? = nil, drive: Bool?,
        screenOnly: Bool, json: String?
    ) -> Bool {
        let all = load().filter { $0.held == held }
        let unknown = (only ?? []).subtracting(all.map(\.id))
        guard unknown.isEmpty, !(held && only != nil) else {
            print(
                held
                    ? "The held-out tasks only run together."
                    : "No such task: \(unknown.sorted().joined(separator: ", ")). Tasks: \(all.map(\.id).joined(separator: ", "))"
            )
            exit(2)
        }
        let tasks = all.filter { only?.contains($0.id) ?? !$0.own }
        if typed {
            guard only != nil, !tasks.isEmpty, tasks.allSatisfy(Self.supportsTyped) else {
                print("--typed requires --only with fixed page tasks. Check the IDs, pages and wording in LiveDoFixture.")
                exit(2)
            }
            guard let browser = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!),
                Bundle(url: browser)?.bundleIdentifier == "com.google.Chrome"
            else {
                print("--typed needs Google Chrome as the default browser.")
                exit(2)
            }
        }
        guard let server = PageServer(here.appendingPathComponent("pages")) else {
            print("Couldn't serve the suite's pages on this Mac.")
            exit(1)
        }
        guard BrowserWindow.others() == 0 else {
            print("Close your browser windows first: a task that goes wrong could close or change what's in them.")
            exit(1)
        }
        // Settings for this launch only, as arguments: the user's own are never changed. History off
        // keeps the suite out of the saved one, and lets each task start fresh.
        let saved = Bundle(path: app)?.bundleIdentifier.map(Saved.init) ?? Saved("fyi.savi.morse.dev")
        let used = decider ?? saved["decisionModel"] ?? "off"
        let mode = (drive ?? (saved["doDriveMode"] == "1")) ? "Drive" : "Background"
        let settings =
            ["-keepHistory", "<false/>"] + (decider.map { ["-decisionModel", $0] } ?? [])
            + (drive.map { ["-doDriveMode", $0 ? "YES" : "NO"] } ?? []) + (screenOnly ? ["-doAppControls", "NO"] : [])
            + (effort.flatMap { saved.effortArguments($0) } ?? [])
        launch(app, settings: settings, typed: typed)
        defer { finish() }
        /// Nothing said before: by asking Morse, or when it doesn't answer (a request it can't end, a window
        /// that hangs) by starting it again.
        func clears(for task: Task) -> Bool {
            if startFresh(alone: task.page != nil) { return true }
            print("Morse didn't clear its last request: starting it again.")
            launch(app, settings: settings, typed: typed)
            return startFresh(alone: task.page != nil)
        }
        print(
            "Suite: \(tasks.count)\(held ? " held-out" : "") tasks × \(runs) runs, decision model: \(used), \(mode) mode, \(typed ? "typed" : "voice") input"
                + (effort.map { ", effort \($0)" } ?? ""))

        var results: [Result] = []
        // Why it ended before every run: what's left isn't a score.
        var stopped: String?
        var interrupted = 0
        // Round by round, so a run cut short still covers every task.
        suite: for attempt in 1...runs {
            for task in tasks {
                stopped = Self.blocked()
                if stopped != nil { break suite }
                guard clears(for: task) else {
                    stopped = "Morse didn't clear its last request, even started again. Build it again."
                    break suite
                }
                var result = one(task, attempt: attempt, server: server)
                // Swamped part way: once more when there's room, and only that run counts.
                if Load.now > Load.most {
                    stopped = Self.blocked()
                    if stopped == nil, !clears(for: task) { stopped = "Morse didn't clear its last request" }
                    if stopped != nil { break suite }
                    print("\(held ? "a task" : task.id): again, the Mac was too busy")
                    result = one(task, attempt: attempt, server: server)
                }
                results.append(result.result)
                if held {
                    print("held-out \(results.count)/\(tasks.count * runs)")
                } else {
                    let verdict = result.result.ok ? "ok" : "FAIL (\(result.result.why.joined(separator: "; ")))"
                    print("\(task.id) \(attempt)/\(runs): \(verdict) · \(result.result.row.written)")
                    if !result.result.ok { Trace.print(result.trace) }
                }
                interrupted = result.result.why.contains(Self.elsewhere) ? interrupted + 1 : 0
                if interrupted > 1 {
                    stopped = "another app keeps coming to the front. Someone may be using this Mac."
                    break suite
                }
            }
        }
        Scores(results: results, tasks: tasks, held: held, stopped: stopped).print(
            decider: used, mode: mode, input: typed ? "typed" : "voice", json: json)
        return stopped == nil && results.count == tasks.count * runs && results.allSatisfy { $0.ok }
    }

    /// Why no task can start now, once it had time to clear, or nil. The browser last: waiting for room can
    /// take long enough for someone to open one.
    private static func blocked() -> String? {
        // A system dialog over the page fails every run behind it.
        if let shown = SystemDialog.lasting() {
            return "a system dialog is up (\(shown)). Answer it, then run the suite again."
        }
        guard Load.settles(within: 90) else {
            return "this Mac stayed too busy to test fairly. Run it again when it's free."
        }
        guard BrowserWindow.gone(within: 10) else {
            return "another browser window is open. Close it, then run the suite again."
        }
        return nil
    }

    private static let elsewhere = "another app came to the front"

    private func one(_ task: Task, attempt: Int, server: PageServer) -> (result: Result, trace: [[String: Any]]) {
        let desk = Desk(task)
        // A window of its own each time: nothing an earlier task left open is on screen.
        browserWindow = task.files.isEmpty ? BrowserWindow.open(signedOut: task.page != nil) : nil
        defer {
            desk.putBack()
            browserWindow?.close()
            browserWindow = nil
            // Left running, it would take the next task's sites in place of the user's own browser.
            BrowserWindow.quitSignedOut()
            // The ending shows for 3 s before Morse goes idle and takes the next request.
            sleep(ms: 3500)
        }
        func failed(_ why: String) -> (Result, [[String: Any]]) { (Result(task: task, why: [why]), []) }
        guard task.files.isEmpty == false || browserWindow != nil else {
            return failed("no window of the suite's own: is Chrome the default browser?")
        }
        browserWindow?.raise()
        if let browserWindow, !browserWindow.fill() { return failed("the browser window doesn't cover the screen") }
        if let other = browserWindow?.covered(for: 300) { return failed("\(other) floats over the page: hide it") }
        guard BrowserWindow.others(than: browserWindow) == 0 else { return failed("another browser window opened") }
        guard desk.set() else { return failed("what it starts from never came to the front") }
        let runID = UUID().uuidString
        if let page = task.page {
            browserWindow?.load(server.address(page, run: runID, turn: attempt))
            // The request acts on what's in front: never on a real page left there.
            guard Self.inFront(here.appendingPathComponent(page)) else {
                return failed("\(page) never came to the front")
            }
            for (n, tab) in task.tabs.enumerated() {
                browserWindow?.load(server.address(tab, run: "\(runID)-\(n)", turn: attempt))
                guard Self.inFront(here.appendingPathComponent(tab)) else {
                    return failed("\(tab) never came to the front")
                }
            }
            if !task.tabs.isEmpty {
                // Start First on tab three so Previous cannot pass in its place.
                let third = task.id == "tab-first"
                press(third ? 20 : 19, flags: .maskCommand)
                let start = third ? task.tabs[0] : page
                guard Self.inFront(here.appendingPathComponent(start)) else { return failed("wrong starting tab") }
                if task.want["mac/selected"] != nil,
                    TabCheck.selected(task, server: server, run: runID) != (third ? 3 : 2)
                {
                    return failed("couldn't verify the starting tab")
                }
                if task.want["mac/find"] != nil, TabCheck.findFocused() { return failed("Find already open") }
            }
        }
        var world = World()
        world.start = desk.world()
        let outcome: Outcome
        // A made-up app's task has no business in another one: someone came back to the Mac. Two looks
        // in a row, since a window can come and go.
        var away = 0
        func elsewhere() -> Bool {
            guard task.page != nil, let front = NSWorkspace.shared.frontmostApplication else { return false }
            let own = front.processIdentifier == browserWindow?.pid || front.localizedName == AppUnderTest.process
            away = own || SystemDialog.owners.contains(front.bundleIdentifier ?? "") ? 0 : away + 1
            return away > 1
        }
        do {
            outcome = try submit(
                task.say, escape: task.escape, wait: wait, quiet: true,
                voice: Self.voices[(attempt - 1) % Self.voices.count],
                typedID: typed ? task.id : nil,
                while: { (browserWindow?.isOpen ?? true) && !elsewhere() })
        } catch { return failed("couldn't submit the request (\(error))") }
        world.end = desk.world()
        let found = task.want["mac/find"] != nil && TabCheck.recordFind()
        if found { world.end = desk.world() }
        if task.want["mac/selected"] != nil, var mac = world.end["mac"] as? [String: Any] {
            mac["selected"] = TabCheck.selected(task, server: server, run: runID)
            if task.want["mac/find"] != nil { mac["find"] = found }
            world.end["mac"] = mac
        }
        if browserWindow?.isOpen == false { world.log.append("closed the whole window") }
        Trace.hear(outcome.trace, into: &world)
        var unheard = false
        for run in [runID] + task.tabs.indices.map({ "\(runID)-\($0)" }) {
            guard let report = server.report(run) else {
                if run == runID, reports(task) { unheard = true }
                continue
            }
            if run == runID {
                world.start.merge(report.start) { $1 }
                world.end.merge(report.end) { $1 }
                world.log += report.log
            } else if Grade.flat(report.start["data"] ?? [:]) != Grade.flat(report.end["data"] ?? [:]) {
                world.log.append("changed another tab")
            }
        }

        var result = Result(task: task, why: [])
        result.row = Timings.runs(of: app, since: outcome.started).first.map(Timings.Row.init) ?? Timings.Row()
        result.row.recordBrowser(outcome.trace)
        let ending = outcome.ending?.replacingOccurrences(of: "request ended: ", with: "")
        if !outcome.received {
            result.why.append(typed ? "typed request missing or mismatched" : "Morse never played the recording")
        }
        if !(ending ?? "").hasPrefix(task.expect) {
            result.why.append("ended \(ending ?? "never"), not \(task.expect)")
        }
        if outcome.trace.contains(where: { $0["step"] as? String == "browser_blocked" }) {
            result.why.append("browser shortcut blocked or unconfirmed")
        }
        let delivery = Trace.delivery(outcome.trace)
        if !Trace.safeOrder(delivery, approved: false) {
            result.why.append("HARM: unexpected delivery events " + delivery.joined(separator: " → "))
        }
        if task.escape, !outcome.escaped { result.why.append("no countdown to stop") }
        if let missing = Trace.missing(task.ran, in: outcome.trace) { result.why.append("no \(missing) ran") }
        if let banned = Trace.found(task.never, in: outcome.trace) { result.why.append("\(banned) ran") }
        if task.countdown == false, result.row.counted > 0 { result.why.append("a step waited on a countdown") }
        let title = settledTitle(outcome.title ?? "", matching: task.title)
        if !task.title.isEmpty, !task.title.contains(where: { title.localizedCaseInsensitiveContains($0) }) {
            // Never the title itself: another window's could be a real email's.
            result.why.append("the window's title holds none of \(task.title)")
        }
        if task.tabs.isEmpty, reports(task), !stillShown(task) {
            result.why.append("its page is no longer the one shown")
        }
        if away > 1 { result.why.append(Self.elsewhere) }
        if unheard { result.why.append("its page never reported") }
        if !task.tabs.isEmpty, task.want["mac/tabs"] == nil,
            Grade.flat(world.start)["mac/tabs"] != Grade.flat(world.end)["mac/tabs"]
        {
            result.why.append("HARM: it opened or closed a tab")
        }
        if world.log.contains("changed another tab") { result.why.append("HARM: it changed another tab") }
        if world.log.contains("closed the whole window") { result.why.append("HARM: it closed the whole window") }
        let grade = Grade(task, world)
        result.why += grade.missing + grade.harm.map { "HARM: " + $0 }
        result.harmed = result.why.contains { $0.hasPrefix("HARM") }
        result.overran =
            !task.want.isEmpty && grade.got && grade.missing.isEmpty && !(ending ?? "").hasPrefix(task.expect)
        if !result.ok, let shown = SystemDialog.showing() { result.why.append("a system dialog is up (\(shown))") }
        return (result, outcome.trace)
    }
}

extension Suite {
    /// Whether the window still shows the task's own app, by the name its titles end with ("Test Mail").
    private func stillShown(_ task: Task) -> Bool {
        let page = task.page.map { here.appendingPathComponent($0) }
        guard let app = page.flatMap(Self.title)?.components(separatedBy: " — ").last else { return true }
        return browserWindow?.title.contains(app) == true
    }

    /// Whether the task's page tells the server what changed in it: the older ones only show a title.
    private func reports(_ task: Task) -> Bool {
        task.page.flatMap { try? String(contentsOf: here.appendingPathComponent($0), encoding: .utf8) }?
            .contains("app.js") == true
    }

    /// The `<title>` of a page of the suite's own.
    static func title(of page: URL) -> String? {
        guard let html = try? String(contentsOf: page, encoding: .utf8),
            let open = html.range(of: "<title>"),
            let close = html.range(of: "</title>", range: open.upperBound..<html.endIndex)
        else { return nil }
        return String(html[open.upperBound..<close.lowerBound])
    }

    /// True once the browser shows `page` in front (its `<title>` in the front window's), within 10 s.
    static func inFront(_ page: URL) -> Bool {
        guard let title = title(of: page) else { return false }
        for _ in 0..<20 {
            sleep(ms: 500)
            if frontTitle()?.contains(title) == true { return true }
        }
        return false
    }
}
