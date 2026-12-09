// Part of the overlay prototype (see main.swift): the drawing protocol, and parsing inline marks.

import AppKit
import QuartzCore

// MARK: - The drawing protocol

struct Plan: Decodable {
    var marks: [Mark]
    var elements: [Element]? = nil  // the numbered elements the model may refer to
}

struct Element: Decodable {
    var id: Int
    var label: String
    var x: Double, y: Double, w: Double, h: Double
    var rect: CGRect { CGRect(x: x, y: y, width: w, height: h) }
}

/// Where a mark goes: a numbered element (preferred: grounded by Accessibility or OCR),
/// a rectangle, or a point.
struct Target: Decodable {
    var element: Int? = nil
    var rect: [Double]? = nil
    var point: [Double]? = nil
}

struct Node: Decodable { var id: String; var text: String; var at: Double? = nil }
struct Edge: Decodable { var from: String; var to: String; var text: String? }

struct Mark: Decodable {
    var kind: String  // point | circle | arrow | highlight | underline | label | board | clear
    var target: Target? = nil
    var from: Target? = nil  // arrow start; defaults to a short way down-left of the target
    var text: String? = nil
    var at: Double? = nil  // seconds after speech starts; the app would use TTS word timings
    var nodes: [Node]? = nil
    var edges: [Edge]? = nil
}


// MARK: - Inline marks: the form a model writes (ADR 0023/0028)

/// Turns an answer with inline marks ("It's here [[circle 21]] and then [[arrow 12 "Export"]]")
/// into a plan. Each mark is timed from where it sits in the text, at a speaking rate of
/// 15 characters a second, and starts 0.3 s before the words after it.
func parseAnswer(_ answer: String, elements: [Element]) -> (Plan, String) {
    var marks: [Mark] = []
    var spoken = ""
    var nodes: [Node] = []
    var edges: [Edge] = []
    var boardAt: Double?
    let pattern = try! NSRegularExpression(pattern: #"\[\[([a-z]+)([^\]]*)\]\]"#)
    var last = answer.startIndex
    for m in pattern.matches(in: answer, range: NSRange(answer.startIndex..., in: answer)) {
        let r = Range(m.range, in: answer)!
        spoken += answer[last..<r.lowerBound]
        last = r.upperBound
        let kind = String(answer[Range(m.range(at: 1), in: answer)!])
        let rest = String(answer[Range(m.range(at: 2), in: answer)!])
        // Words, with "quoted text" kept together.
        let parts = try! NSRegularExpression(pattern: #""([^"]*)"|(\S+)"#)
            .matches(in: rest, range: NSRange(rest.startIndex..., in: rest))
            .map { pm -> String in
                let g = pm.range(at: 1).location != NSNotFound ? 1 : 2
                return String(rest[Range(pm.range(at: g), in: rest)!])
            }
        let at = max(0, Double(spoken.count) / 15 - 0.3)
        func target(_ s: String?) -> Target? {
            guard let s else { return nil }
            if s.hasPrefix("@") {
                let xy = s.dropFirst().split(separator: ",").compactMap { Double($0) }
                return xy.count == 2 ? Target(point: xy) : nil
            }
            return Int(s).map { Target(element: $0) }
        }
        switch kind {
        case "node":
            if parts.count >= 2 { boardAt = boardAt ?? at; nodes.append(Node(id: parts[0], text: parts[1], at: at - (boardAt ?? at))) }
        case "edge":
            if parts.count >= 2 { edges.append(Edge(from: parts[0], to: parts[1], text: parts.count > 2 ? parts[2] : nil)) }
        case "clear":
            marks.append(Mark(kind: "clear", at: at))
        default:
            marks.append(Mark(kind: kind, target: target(parts.first), text: parts.count > 1 ? parts[1] : nil, at: at))
        }
    }
    spoken += answer[last...]
    spoken = spoken.replacingOccurrences(of: #"\s+([,.])"#, with: "$1", options: .regularExpression)
        .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
    if !nodes.isEmpty { marks.append(Mark(kind: "board", at: boardAt, nodes: nodes, edges: edges)) }
    return (Plan(marks: marks, elements: elements), spoken)
}
