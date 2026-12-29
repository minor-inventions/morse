// No app launch, permissions, browser or desktop input.
import Foundation

let suite = Suite(path: "evals/do/suite.json", app: "")
precondition(!suite.typed)
let tasks = suite.load()
let pages = tasks.filter { !$0.held && !$0.own && $0.page != nil }
precondition(!pages.isEmpty && pages.allSatisfy(Suite.supportsTyped))
precondition(tasks.filter { $0.page == nil || $0.own || $0.held }.allSatisfy { !Suite.supportsTyped($0) })

func tab(_ id: String, _ request: String) -> Suite.Task {
    Suite.Task(["id": id, "say": request, "page": "pages/mail.html"])!
}
let next = tab("tab-next", "next tab")
precondition(Suite.supportsTyped(next))
precondition(Suite.supportsTyped(tab("tab-twins", "next tab")))
precondition(Suite.supportsTyped(tab("tab-previous", "previous tab")))
precondition(!Suite.supportsTyped(tab("unknown", "next tab")))
precondition(!Suite.supportsTyped(tab("tab-next", "previous tab")))
var other = next
other.page = "pages/shop.html"
precondition(!Suite.supportsTyped(other))
other = next
other.volume = 50
precondition(!Suite.supportsTyped(other))
other = next
other.own = true
precondition(!Suite.supportsTyped(other))

let receipt = ["step": "heard", "line": next.say]
precondition(confirmedTyped(next.say, in: [receipt]))
precondition(!confirmedTyped(next.say, in: []))
precondition(!confirmedTyped("previous tab", in: [receipt]))
precondition(!confirmedTyped(next.say, in: [receipt, receipt]))

let scores = Scores(results: [.init(task: next, why: [])], tasks: [next], held: false, stopped: nil)
for input in ["typed", "voice"] {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    scores.print(decider: "off", mode: "Background", input: input, json: url.path)
    let report = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    precondition(report["input"] as? String == input && report["mode"] as? String == "Background")
}
print("Checked \(pages.count) live page fixtures, unsupported inputs and both report modes.")
