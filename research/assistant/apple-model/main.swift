import Foundation
import FoundationModels

@Generable struct Mark { 
  @Guide(description: "one of: point, circle, arrow, highlight, label") var kind: String
  @Guide(description: "id of a numbered element from the list") var element: Int
  @Guide(description: "short spoken sentence that goes with this mark") var say: String
}
@Generable struct Plan { @Guide(.count(1...4)) var marks: [Mark] }

let model = SystemLanguageModel.default
print("availability:", model.availability)
guard case .available = model.availability else { exit(1) }

func ms(_ d: Duration) -> Int { Int(d.components.seconds * 1000 + d.components.attoseconds / 1_000_000_000_000_000) }
let clock = ContinuousClock()

// 1. Plain answer, streamed: time to first token and rate.
for q in ["Warm up: say hi.", "Explain in three short sentences how large language models work.", "Explain in three short sentences how large language models work.", "Explain in three short sentences how large language models work.", "Explain in three short sentences how large language models work.", "In two sentences, what does a Save button in a toolbar do?"] {
  let s = LanguageModelSession(instructions: "You are Morse, a voice assistant. Answer briefly, in plain speech.")
  let t0 = clock.now; var first: Duration? = nil; var last = ""
  for try await part in s.streamResponse(to: q) { if first == nil { first = clock.now - t0 }; last = part.content }
  let total = clock.now - t0
  print("Q:", q); print("  first ms:", ms(first!), "total ms:", ms(total), "chars:", last.count, "≈chars/s:", Int(Double(last.count) / (Double(ms(total))/1000)))
  print("  A:", last.prefix(300))
}
// 2. Guided generation: drawing plan from numbered elements.
let elements = """
Screen elements (id: role, label):
1: button, "Save"
2: button, "Cancel"
3: text field, "File name: report.txt"
4: popup, "Format: Plain Text"
5: checkbox, "Hide extension"
"""
let s2 = LanguageModelSession(instructions: "You point at things on the user's screen while explaining. Use only the ids given.")
for _ in 0..<3 {
let s2 = LanguageModelSession(instructions: "You point at things on the user's screen while explaining. Use only the ids given.")
let t1 = clock.now
let r = try await s2.respond(to: elements + "\nUser asked: how do I save this as a PDF?", generating: Plan.self)
print("guided ms:", ms(clock.now - t1))
for m in r.content.marks { print("  ", m.kind, m.element, m.say) }
}
