#if DEBUG
    import Foundation
    import MorseDo
    import MorseModels
    import MorseSearch
    import MorseShell
    import Synchronization

    /// Runs evals/requests/set.json: does Morse understand what was asked, however it was said? Each
    /// request goes through routing, the text turn and, for a task, the first steps of the plan on
    /// a made-up empty Mac. Nothing is opened, clicked or looked at. `scripts/score_requests.py` adds it up.
    /// Requests from someone's real use stay on their Mac, in `mine`, and join the set when that file exists.
    /// Their results carry only the case's id: neither what was said nor the reply is written down again.
    extension AppModel {
        private struct Case: Decodable, Sendable {
            let id, group, kind, request: String
            let expect: [String]
            let does: [String]?
            let earlier: [[String]]?
            /// Minutes since the last of `earlier`.
            let ago: Double?
            /// False for everyday words that must not open one of `ImaginaryMac.others`.
            let opens: Bool?
        }

        private struct Row: Encodable, Sendable {
            let id, group, kind: String
            var request: String
            let expect: [String]
            let run: Int
            let route, got: String
            var plan: String
            let ms: Int
            let passed: Bool
        }

        func evaluateRequests(_ set: URL, into folder: URL) async {
            let file = folder.appendingPathComponent("requests.jsonl")
            let runs = ProcessInfo.processInfo.environment["MORSE_REQUEST_RUNS"].flatMap(Int.init) ?? 1
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let own = set.lastPathComponent == "set.json" ? "requests.json" : "requests-" + set.lastPathComponent
                let mine = URL.applicationSupportDirectory.appending(path: "Morse/Recordings/" + own)
                var cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: set))
                var real: Set<String> = []
                if FileManager.default.fileExists(atPath: mine.path) {
                    let found = try JSONDecoder().decode([Case].self, from: Data(contentsOf: mine))
                    real = Set(found.map(\.id))
                    cases += found
                }
                let planner = try assistant.makePlanner()
                var lines = ""
                func save() { try? Data(lines.utf8).write(to: file, options: .atomic) }
                let work = (1...max(1, runs)).flatMap { run in cases.map { (run, $0) } }
                let engine = intentEngine
                await withTaskGroup(of: Row.self) { group in
                    var next = 0
                    func add() {
                        guard next < work.count else { return }
                        let (run, item) = work[next]
                        next += 1
                        group.addTask { [planner] in
                            await Self.score(item, run: run, planner: planner, engine: engine)
                        }
                    }
                    for _ in 0..<4 { add() }
                    for await var row in group {
                        if real.contains(row.id) { (row.request, row.plan) = ("(yours)", "") }
                        if let data = try? JSONEncoder().encode(row) {
                            lines += String(decoding: data, as: UTF8.self) + "\n"
                            save()
                        }
                        add()
                    }
                }
                lines += #"{"done":true}"# + "\n"
                save()
            } catch { try? Data("failed: \(error)\n".utf8).write(to: file) }
        }

        nonisolated private static func score(
            _ item: Case, run: Int, planner: any Planner, engine: (any LocalTextEngine)?
        ) async -> Row {
            var history = RecentDictations()
            let said = Date.now - (item.ago ?? 0) * 60
            for turn in item.earlier ?? [] { history.add(turn[0], app: "", at: said, answer: turn[1], steps: []) }
            let start = ContinuousClock.now
            // MORSE_ASK_ALOUD=1 asks as a held Do it key does, not as typed in the chat.
            let aloud = ProcessInfo.processInfo.environment["MORSE_ASK_ALOUD"] == "1"
            let incoming = AssistantRequest(
                item.request, entry: aloud ? .shortcut : .chat, history: history.entries, planner: planner)
            let destination = await incoming.resolve(
                planner: planner, engine: engine, applicationExists: { ImaginaryMac.has($0) })
            let route: AssistantIntent
            var got: String
            var task: String?
            switch destination {
            case .ask: (route, got) = (.clarify, "ask")
            case .visual(let visual): (route, got) = (visual == .draw ? .draw : .edit, "draw")
            case .task(let intent, let question): (route, got, task) = (intent, intent.rawValue, question)
            case .text(let intent): (route, got) = (intent, intent.rawValue)
            case .openDrawing, .correction, .classify: (route, got) = (.clarify, "failed")
            }
            var words = ""
            func follow(fromReply: Bool = false) -> String {
                planner.task(
                    item.request,
                    withHistory: Chat.task(item.request, history: history.entries, fromReply: fromReply))
            }
            switch route {
            case .review: got = "look"
            case .draw, .edit: got = "draw"
            case .local, .act: (got, task) = ("act", task ?? item.request)
            case .continueAction: (got, task) = ("act", follow())
            case .answer, .followUp, .clarify:
                guard case .text = destination else { break }
                switch try? await AssistantReply.converse(
                    item.request, planner: planner, history: history.entries, memory: .init(.on),
                    apps: ImaginaryMac.sent, mayDraw: !aloud, spoken: aloud
                ).reply {
                case .text(let text):
                    let table = RichReply(text).blocks.contains { if case .table = $0 { true } else { false } }
                    (got, words) = (table ? "table" : "text", String(text.prefix(200)))
                case .illustrated(let text, _): (got, words) = ("draw", String(text.prefix(200)))
                case .look: got = "look"
                case .offerLook: got = "offerLook"
                case .act: (got, task) = ("act", follow(fromReply: true))
                case .offerAct: got = "offerAct"
                case nil: got = "failed"
                }
            }
            var aimed = true
            if let task {
                let mac = ImaginaryMac(wanted: item.does ?? [])
                let agent = AgentRun(
                    task: task, planner: planner, observer: mac, executor: mac, turns: 3,
                    quick: route == .local || QuickCommand.parse(item.request) != nil, richAnswer: true,
                    apps: { ImaginaryMac.sent })
                let ending = try? await agent.run { _ in }
                if case .asked = ending, item.expect.contains("ask") { got = "ask" }
                words = mac.said
                aimed = mac.reached && (item.opens != false || !mac.openedOther)
            }
            let ms = Int((start.duration(to: .now) / .milliseconds(1)).rounded())
            return Row(
                id: item.id, group: item.group, kind: item.kind, request: item.request,
                expect: item.expect, run: run,
                route: route.rawValue, got: got, plan: words, ms: ms,
                passed: (item.opens == false || item.expect.contains(got)) && (got != "act" || aimed))
        }
    }

    /// A Mac with an empty screen and a fixed set of apps. It writes down what a plan would do and
    /// ends it as soon as it has aimed at the right thing.
    private final class ImaginaryMac: Observer, CommandExecutor {
        static let apps =
            [
                "google chrome", "chrome", "safari", "slack", "messages", "mail", "notes", "calendar", "reminders",
                "music",
                "spotify", "notion", "figma", "discord", "zoom", "zoom.us", "facetime", "terminal", "activity monitor",
                "system settings", "maps", "photos", "finder", "textedit", "preview", "app store", "keynote", "clock",
            ] + others.map { $0.lowercased() }
        /// The ones whose names go with a request, as in the app. The same list as evals/assistant-apps.txt.
        static let others = [
            "1Password", "Anki", "Arc", "Audacity", "Bear", "Blender", "Claude", "Craft", "Cursor", "Discord",
            "Docker", "Evernote", "Fantastical", "Figma", "Firefox", "Framer", "Ghostty", "GitHub Desktop",
            "Google Chrome", "Linear", "Loom", "Microsoft Excel", "Microsoft Word", "Miro", "Notion",
            "Obsidian", "Postman", "Raycast", "Signal", "Sketch", "Slack", "Spotify", "Superhuman", "TablePlus",
            "Telegram", "Things", "Todoist", "Tuple", "VLC", "Warp", "WhatsApp", "Zed", "Zoom",
        ]
        /// `MORSE_REQUEST_NAMES=0` leaves the names out of the request, to compare.
        static let sent = ProcessInfo.processInfo.environment["MORSE_REQUEST_NAMES"] == "0" ? [] : others
        static func has(_ name: String) -> Bool { apps.contains(name.lowercased()) }

        private let wanted: [String]
        private let lines = Mutex([String]())
        private let hit = Mutex(false)
        private let front = Mutex("Finder")
        private let other = Mutex(false)
        init(wanted: [String]) { self.wanted = wanted }

        var isLive: Bool { false }
        var reachesBehind: Bool { true }
        var said: String { lines.withLock { $0.joined(separator: " | ") } }
        var reached: Bool { wanted.isEmpty || hit.withLock { $0 } }
        var openedOther: Bool { other.withLock { $0 } }
        func note(_ line: String) { lines.withLock { $0.append(String(line.prefix(160))) } }

        /// The app the last `open` brought forward, as on a real Mac.
        func observe() async throws -> Sight { Sight(app: front.withLock { $0 }) }

        func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
            var line = "\(command)"
            switch command {
            case .open(.app(let name)):
                line = "open \(name)"
                guard Self.has(name) else {
                    note(line + " (not installed)")
                    throw StepRefusal("there's no app named \(name)")
                }
                front.withLock { $0 = name }
                if Self.others.contains(where: { $0.lowercased() == name.lowercased() }) {
                    other.withLock { $0 = true }
                }
            case .open(.web(let url)):
                line = "open \(url.absoluteString)"
                front.withLock { $0 = "Google Chrome" }
            case .open(.mail(let url)):
                line = "open \(url.absoluteString)"
                front.withLock { $0 = "Mail" }
            case .open(.gmail(let link)):
                line = "open \(link.url.absoluteString)"
                front.withLock { $0 = "Google Chrome" }
            case .say(let text): line = "say \(text)"
            case .done(let text): line = "done \(text ?? "")"
            default: break
            }
            note(line)
            // Saying the name isn't doing it.
            var acts = true
            switch command {
            case .say, .done, .ask, .show: acts = false
            default: break
            }
            if acts, wanted.contains(where: { line.localizedCaseInsensitiveContains($0) }) {
                hit.withLock { $0 = true }
                throw CancellationError()
            }
            return "done"
        }
    }
#endif
