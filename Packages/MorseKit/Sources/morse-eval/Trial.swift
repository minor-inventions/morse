import Foundation
import MorseDictation

/// Only on explicit request. Never include transcripts in scoreboard JSON.
func printTrial(id: String, outcome: Outcome) throws {
    var trial = ["id": id]
    switch outcome {
    case .paste(let text):
        trial["status"] = "ok"
        trial["text"] = text
    case .skip:
        trial["status"] = "error"
    }
    print("trial " + String(decoding: try JSONEncoder().encode(trial), as: UTF8.self))
}
