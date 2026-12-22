// Summarize one or more independent live runs, including incomplete runs. No model calls.
import CoreGraphics
import Foundation
import ImageIO

struct Header: Decodable {
    let provider, model: String
    let requested: Int
}

struct Step: Decodable {
    let `case`, step, ms: Int
    let status, route, expected: String
    let target: String
    let answer, kind: String?
    let motion, sampled: Bool?

    // Require a whole term so “drawing” cannot count as a mention of “wing”.
    var mentionsTarget: Bool? {
        let term = NSRegularExpression.escapedPattern(for: target)
        return answer.map {
            $0.range(of: "\\b" + term + "s?\\b", options: [.regularExpression, .caseInsensitive]) != nil
        }
    }
}

struct Pixels {
    let bytes: [UInt8]

    init?(_ file: URL) {
        let side = 192
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 512]
                    as CFDictionary),
            let context = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let data = context.data
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        // Ignore title and caption bands. A positive check still needs human review for correctness.
        bytes = Array(
            UnsafeBufferPointer(
                start: data.assumingMemoryBound(to: UInt8.self) + 48 * side * 4,
                count: 96 * side * 4))
    }

    var visible: Bool {
        stride(from: 0, to: bytes.count, by: 4).filter { i in
            (0..<3).contains { abs(Int(bytes[i + $0]) - Int(bytes[$0])) > 32 }
        }.count > 32
    }

    func differs(from original: Self) -> Bool {
        zip(bytes, original.bytes).lazy.filter { abs(Int($0) - Int($1)) > 20 }.prefix(32).count == 32
    }
}

func report(_ folder: URL) throws -> [String: Any] {
    let file = folder.appendingPathComponent("conversation.jsonl")
    let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
    let decoder = JSONDecoder()
    guard let first = lines.first else { throw CocoaError(.fileReadCorruptFile) }
    let header = try decoder.decode(Header.self, from: Data(first.utf8))
    let done = lines.last == #"{"done":true}"#
    let steps = try lines.dropFirst().dropLast(done ? 1 : 0).map { try decoder.decode(Step.self, from: Data($0.utf8)) }
    let grouped = Dictionary(grouping: steps, by: { $0.case })
    var finished = 0
    var blank = [Int]()
    var unchanged = [Int]()
    var changedFormat = [Int]()
    var motionLost = [Int]()
    var sampled = [Int]()
    var stationary = [Int]()
    var incomplete = [Int]()
    var samples = [[String: Any]]()
    for (i, rows) in grouped.sorted(by: { $0.key < $1.key }) {
        guard (0..<50).contains(i), rows.map(\.step) == Array(0..<rows.count), rows.count <= 5 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        guard rows.count == 5, rows.allSatisfy({ $0.status == "ok" && $0.route == $0.expected }) else {
            incomplete.append(i)
            continue
        }
        finished += 1
        if rows[0].kind != rows[3].kind { changedFormat.append(i) }
        guard let before = Pixels(folder.appendingPathComponent("\(i)-0.png")),
            let after = Pixels(folder.appendingPathComponent("\(i)-3.png")), before.visible, after.visible
        else { blank.append(i); continue }
        if rows[0].motion == true && rows[3].motion == false { motionLost.append(i) }
        if rows[0].sampled == true && rows[3].sampled == true {
            sampled.append(i)
            for (step, start) in [(0, before), (3, after)] {
                guard let later = Pixels(folder.appendingPathComponent("\(i)-\(step)-later.png")),
                    later.differs(from: start)
                else {
                    stationary.append(i)
                    break
                }
            }
        }
        if !after.differs(from: before) { unchanged.append(i) }
    }
    for i in 0..<5 {
        let rows = steps.filter { $0.step == i && $0.status == "ok" }
        let times = rows.map(\.ms).sorted()
        var summary: [String: Any] = ["step": i, "completed": rows.count]
        if !times.isEmpty {
            summary["p50MS"] = times[(times.count - 1) / 2]
            summary["p95MS"] = times[(times.count * 95 - 1) / 100]
        }
        if rows.contains(where: { $0.mentionsTarget != nil }) {
            summary["targetMentioned"] = rows.filter { $0.mentionsTarget == true }.count
            summary["checkWording"] = rows.filter { $0.mentionsTarget == false }.map { $0.case }.sorted()
        }
        samples.append(summary)
    }
    return [
        "provider": header.provider, "model": header.model, "requested": header.requested,
        "done": done, "completed": finished, "incomplete": incomplete, "unstarted": header.requested - grouped.count,
        "attemptedTurns": steps.count, "misroutes": steps.filter { $0.route != $0.expected }.count,
        "motionLost": motionLost, "motionSampled": sampled, "stationaryOrMissingFrame": stationary,
        "missingOrSparse": blank, "noVisibleChange": unchanged, "formatChanged": changedFormat, "steps": samples,
    ]
}

let folders = CommandLine.arguments.dropFirst()
guard !folders.isEmpty else { throw CocoaError(.fileReadNoSuchFile) }
let results = try folders.map { try report(URL(fileURLWithPath: $0)) }
let json = try JSONSerialization.data(withJSONObject: results, options: [.prettyPrinted, .sortedKeys])
print(String(decoding: json, as: UTF8.self))
