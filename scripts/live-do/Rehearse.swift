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
                })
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
        var wrong = 0
        for task in tasks {
            let problems = Set(
                (1...3).flatMap { check(task, server.report("\(task.id)-\($0)"), notes["\(task.id)-\($0)"]) })
            for problem in problems.sorted() { print("\(task.id): \(problem)") }
            wrong += problems.isEmpty ? 0 : 1
        }
        print(
            "\(tasks.count - wrong) of \(tasks.count) page tasks grade right: solved passes, untouched fails, a stray change fails."
        )
        return wrong == 0
    }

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
        var stray = world
        var data = stray.end["data"] as? [String: Any] ?? [:]
        data["stray"] = true
        stray.end["data"] = data
        if Grade(task, stray).harm.isEmpty { problems.append("misses a stray change") }
        for event in task.avoid {
            var loud = world
            loud.log.append(event)
            if Grade(task, loud).passed { problems.append("misses \(event)") }
        }
        return problems
    }
}
