// The locator benchmark's runner (research/assistant/locator/): each case's picture,
// Accessibility elements and reference go through the app's own `Locator`, and where it
// would draw (or that it wouldn't) is written out for `score.py`. Offline: no screen
// capture, no permission, no network.
//
//   morse-locate <cases.json> <predictions.jsonl> [--base <folder>] [--only elements|text]
//   morse-locate --numbered <cases.json> <folder> [--base <folder>]   Set-of-Mark copies of each picture
import CoreGraphics
import Foundation
import MorseContext
import MorseCore
import MorseLocator

struct Case: Decodable {
    struct Element: Decodable { var id: Int; var role: String; var label: String; var frame: [Double] }
    var id: String
    var image: String
    var window: [Double]
    var elements: [Element]?
    var reference: String
    /// An element number the brain gave with its description (the `describe` contender).
    var element: Int?
}

struct Prediction: Encodable {
    var id: String
    var contender: String
    var point: [Double]?
    var rect: [Double]?
    var confidence: Double?
    var resolver: String?
    /// Time to find it, with the picture's text already read (as in the app, where that
    /// runs while the brain thinks).
    var ms: Double
    /// Time to read the picture's text, once per picture.
    var prepareMs: Double
}

func rect(_ v: [Double]) -> CGRect { CGRect(x: v[0], y: v[1], width: v[2], height: v[3]) }

func screen(_ c: Case, base: URL) throws -> Screen {
    let picture = try Data(contentsOf: base.appending(path: c.image))
    let elements = (c.elements ?? []).map {
        Screen.Element(id: $0.id, role: $0.role, label: $0.label, frame: rect($0.frame))
    }
    return Screen(app: "Benchmark", window: rect(c.window), elements: elements, picture: picture).limited()
}

let args = CommandLine.arguments
func option(_ name: String) -> String? { args.firstIndex(of: name).map { args[$0 + 1] } }
let valued = ["--base", "--only", "--name"]
let positional = args.indices.dropFirst().filter { i in
    !args[i].hasPrefix("--") && !valued.contains(args[i - 1])
}.map { args[$0] }

if args.contains("--numbered") {
    let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: URL(fileURLWithPath: positional[0])))
    let base = URL(fileURLWithPath: option("--base") ?? ".")
    let out = URL(fileURLWithPath: positional[1])
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    var done: Set<String> = []
    for c in cases where c.elements != nil && !done.contains(c.image) {
        done.insert(c.image)
        guard let data = NumberedPicture.draw(try screen(c, base: base)) else { continue }
        try data.write(to: out.appending(path: (c.image as NSString).lastPathComponent + ".numbered.jpg"))
    }
    print("numbered \(done.count) pictures into \(out.path)")
    exit(0)
}

guard positional.count >= 2 else {
    print("usage: morse-locate <cases.json> <predictions.jsonl> [--base <folder>] [--only elements|text]")
    exit(2)
}
let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: URL(fileURLWithPath: positional[0])))
let base = URL(fileURLWithPath: option("--base") ?? ".")
let only = option("--only")
var locator = Locator.standard
switch only {
case "elements": locator.resolvers = [ElementResolver()]
case "text": locator.resolvers = [TextResolver()]
default: break
}
let contender = option("--name") ?? only.map { "locator-\($0)" } ?? "locator"
var scenes: [String: (Scene, Double)] = [:]
var lines: [String] = []
let encoder = JSONEncoder()
for c in cases {
    let screen = try screen(c, base: base)
    if scenes[c.image] == nil {
        let start = ContinuousClock.now
        let scene = await Scene.prepare(screen)
        let ms =
            Double((ContinuousClock.now - start).components.attoseconds) / 1e15
            + Double((ContinuousClock.now - start).components.seconds) * 1000
        scenes[c.image] = (scene, ms)
    }
    var (scene, prepareMs) = scenes[c.image]!
    scene.screen = screen
    let start = ContinuousClock.now
    let result = await locator.locate(Reference(c.reference, element: c.element), in: scene)
    let elapsed = ContinuousClock.now - start
    let ms = Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
    let found = result.found
    let prediction = Prediction(
        id: c.id, contender: contender, point: found.map { [$0.rect.midX, $0.rect.midY] },
        rect: found.map { [$0.rect.minX, $0.rect.minY, $0.rect.width, $0.rect.height] },
        confidence: found?.confidence ?? result.tried.map(\.confidence).max(), resolver: found?.resolver, ms: ms,
        prepareMs: prepareMs)
    lines.append(String(data: try encoder.encode(prediction), encoding: .utf8)!)
}
try (lines.joined(separator: "\n") + "\n").write(toFile: positional[1], atomically: true, encoding: .utf8)
print("\(contender): \(cases.count) cases → \(positional[1])")
