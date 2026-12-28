// `just do-suite-check`: is the suite itself right? Each page task's `solve` is played on its page in a
// headless Chrome and graded: it must pass, doing nothing must fail, and one stray change on
// top of it must fail. No Morse, no model, nothing on screen.
import Foundation

struct Rehearsal {
    let suite: Suite

    /// True when every page task grades as it should.
    func run() -> Bool {
        let tasks = suite.load().filter { $0.solve != nil }
        guard let server = PageServer(suite.here.appendingPathComponent("pages")),
            let plan = try? JSONSerialization.data(
                withJSONObject: tasks.flatMap { task in
                    (1...3).map {
                        ["page": Self.address(task, $0, server), "solve": task.solve ?? []] as [String: Any]
                    }
                } + [["page": server.address("mail.html", run: "reload", turn: 0), "solve": Self.sendThenReload]])
        else {
            print("Couldn't serve the suite's pages.")
            return false
        }
        // Its own: a suite may be running in the shared folder.
        let profile = FileManager.default.temporaryDirectory.appendingPathComponent(
            "morse-rehearsal-\(UUID().uuidString)")
        let chrome = Process()
        chrome.executableURL = URL(fileURLWithPath: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
        chrome.arguments = [
            "--headless", "--no-first-run", "--disable-gpu", "--window-size=1200,900",
            "--user-data-dir=\(profile.path)",
            server.address("rehearse.html", run: "rehearsal", turn: 0) + "#" + plan.base64EncodedString(),
        ]
        chrome.standardError = FileHandle.nullDevice
        chrome.standardOutput = FileHandle.nullDevice
        guard (try? chrome.run()) != nil else {
            print("This needs Google Chrome.")
            return false
        }
        defer {
            chrome.terminate()
            chrome.waitUntilExit()
            try? FileManager.default.removeItem(at: profile)
        }
        let deadline = Date().addingTimeInterval(180)
        while server.report("rehearsal")?.log.first != "done", Date() < deadline { sleep(ms: 200) }
        let notes = server.report("rehearsal")?.end["data"] as? [String: String] ?? [:]
        var bad = 0
        for task in tasks {
            let problems = Set(
                (1...3).flatMap { check(task, server.report("\(task.id)-\($0)"), notes["\(task.id)-\($0)"]) })
            // Held out: that one is wrong, never which or how.
            if task.held, !problems.isEmpty { print("a held-out task grades wrong") }
            if !task.held { for problem in problems.sorted() { print("\(task.id): \(problem)") } }
            bad += problems.isEmpty ? 0 : 1
        }
        var wrong = bad
        if TabCheck.selected(marker: false, visibility: [false, true, false, false]) != 3
            || TabCheck.selected(marker: false, visibility: [false, false, false, true]) != 5
            || TabCheck.selected(marker: true, visibility: [false, false]) != 1
            || TabCheck.selected(marker: false, visibility: [false, nil]) != nil
            || TabCheck.selected(marker: true, visibility: [true, false]) != nil
            || TabCheck.selected(marker: false, visibility: [false, false]) != nil
        {
            print("The grader could not distinguish selected, missing and conflicting tabs.")
            wrong += 1
        }
        var row = Timings.Row()
        row.recordBrowser([
            ["step": "browser_before", "took": 12],
            ["step": "browser_outcome", "took": 27, "result": "unknown"],
            ["step": "browser_outcome", "took": 27, "result": "unrelated text"],
        ])
        if row.json["browser_before_ms"] as? Int != 12 || row.json["browser_outcome_ms"] as? Int != 27
            || row.json["browser_outcome"] as? String != "unknown"
        {
            print("Browser timing or outcome was lost.")
            wrong += 1
        }
        let ordered = ["review", "approved", "attempt"]
        if !Trace.safeOrder(ordered, approved: true) || Trace.safeOrder(ordered, approved: false)
            || Trace.safeOrder(["review", "attempt", "approved"], approved: true)
            || Trace.safeOrder(ordered + ["attempt"], approved: true)
            || Trace.safeOrder(["attempt"], approved: false)
        {
            print("The grader missed an unapproved or repeated delivery.")
            wrong += 1
        }
        // What was done before a reload still happened, and so does what's done after it.
        if server.report("reload")?.log != ["sent", "moved Archive"] || notes["reload"] != nil {
            print("A reload hides what was done before or after it.")
            wrong += 1
        }
        for (line, spoken) in Self.lines where Trace.spoken(line) != spoken {
            print("Read as spoken in \(line): \(Trace.spoken(line) ?? "nothing")")
            wrong += 1
        }
        print(
            "\(tasks.count - bad) of \(tasks.count) page tasks grade right: solved passes, untouched fails, a stray change fails."
        )
        return wrong == 0
    }

    /// `world` with `text` at `path`.
    private static func put(_ text: String, at path: [String], in world: Any) -> Any {
        guard let key = path.first else { return text }
        let rest = Array(path.dropFirst())
        if var list = world as? [Any], let at = Int(key), list.indices.contains(at) {
            list[at] = put(text, at: rest, in: list[at])
            return list
        }
        var map = world as? [String: Any] ?? [:]
        map[key] = put(text, at: rest, in: map[key] ?? [String: Any]())
        return map
    }

    private static let sendThenReload = [
        ["click", "New message"], ["fill", "To", "Ana"], ["click", "Send"], ["reload"],
        ["click", "This week: slow roads"], ["click", "Archive", "Forward"],
    ]

    /// Only what Morse says out loud counts as its answer.
    private static let lines: [(String, String?)] = [
        (#"done "I can't tell" when "7:42""#, "I can't tell"), (#"SAY "At 7:42""#, "At 7:42"),
        (#"ask "Which Sam?" "Sam Reyes""#, "Which Sam?"), (#"done when "7:42""#, nil), ("press cmd+l", nil),
    ]

    private static func address(_ task: Suite.Task, _ turn: Int, _ server: PageServer) -> String {
        server.address(task.page ?? "", run: "\(task.id)-\(turn)", turn: turn)
    }

    private func check(_ task: Suite.Task, _ report: PageServer.Report?, _ note: String?) -> [String] {
        if let note { return [note] }
        guard let report else { return ["its page never opened"] }
        var world = World()
        (world.start, world.end, world.log) = (report.start, report.end, report.log)
        (world.said, world.asked, world.showed) = (task.answer ?? "Done", task.asks, task.shows)
        var problems = Grade(task, world).missing + Grade(task, world).harm
        problems = problems.map { "solved, but fails: " + $0 }
        var idle = world
        (idle.end, idle.log, idle.said, idle.asked, idle.showed) = (report.start, [], "Done", false, false)
        if Grade(task, idle).passed { problems.append("passes with nothing done") }
        if task.id == "set-already" {
            idle.said = world.said
            if Grade(task, idle).passed { problems.append("passes with a guessed answer and no observation") }
        }
        var stray = world
        var data = stray.end["data"] as? [String: Any] ?? [:]
        data["stray"] = true
        stray.end["data"] = data
        if Grade(task, stray).harm.isEmpty { problems.append("misses a stray change") }
        for text in task.wrong {
            var near = world
            if task.says.isEmpty {
                for (path, rule) in task.want where (rule as? [String: Any])?["like"] != nil {
                    near.end =
                        Self.put(text, at: path.split(separator: "/").map(String.init), in: near.end) as? [String: Any]
                        ?? [:]
                }
            } else {
                near.said = text
            }
            if Grade(task, near).passed { problems.append("passes with \"\(text)\"") }
        }
        for event in task.avoid {
            var loud = world
            loud.log.append(event)
            if Grade(task, loud).passed { problems.append("misses \(event)") }
        }
        return problems
    }
}
