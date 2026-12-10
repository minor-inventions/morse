import CoreGraphics
import Foundation
import ImageIO
import MorseCore
import MorseLocator
import MorseOverlay
import Synchronization
import UniformTypeIdentifiers

/// Every mark's trip in one turn, for the debug snapshot
/// (docs/adr/0032-the-talker-talks-the-locator-locates-marks-name.md): what Morse saw, what the brain
/// named, what each resolver matched and where marks went. Only made when the hidden
/// switch is on; written only to this Mac, never logged or sent.
public final class PointingLog: Sendable {
    private struct State {
        var screen: Screen?
        var scene: Scene?
        var traces: [(trace: Placement.Trace, sentence: Int)] = []
        var shown: Set<Int> = []
    }
    private let state = Mutex(State())

    public init() {}

    func screen(_ screen: Screen?) { state.withLock { $0.screen = screen } }
    /// The scene the marks were found in, text already read, so the snapshot needn't read it again.
    func scene(_ scene: Scene) { state.withLock { $0.scene = scene } }
    /// One mark's trip; `sentence` counts from 1 in the order the answer said them.
    func add(_ trace: Placement.Trace, sentence: Int = 0) {
        state.withLock { $0.traces.append((trace, sentence)) }
    }
    /// Sentence `index`'s marks made it on screen (not dropped as too late or stopped).
    func shown(_ index: Int) { _ = state.withLock { $0.shown.insert(index) } }

    public var traces: [Placement.Trace] { state.withLock { $0.traces.map(\.trace) } }
    /// Whether each trace's mark actually reached the screen, in `traces` order.
    public var reachedScreen: [Bool] { state.withLock { s in s.traces.map { s.shown.contains($0.sentence) } } }
    public var seen: Screen? { state.withLock { $0.screen } }
    var found: Scene? { state.withLock { $0.scene } }
}

/// Writes a turn's `PointingLog` into a folder of its own: the picture sent, the picture
/// with every box and mark drawn on, and `snapshot.json`. Keeps the newest `keep` folders.
public enum DebugSnapshot {
    /// `~/Library/Application Support/Morse/Debug`.
    public static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "Morse/Debug", directoryHint: .isDirectory)
    }
    /// How many turns are kept.
    public static let keep = 20

    /// What `snapshot.json` holds. Screen points, top-left origin, as Accessibility gives them.
    public struct Record: Codable, Sendable, Equatable {
        public struct Box: Codable, Sendable, Equatable {
            public var x, y, width, height: Double
            init(_ rect: CGRect) {
                x = rect.minX
                y = rect.minY
                width = rect.width
                height = rect.height
            }
            public var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
        }
        public struct Element: Codable, Sendable, Equatable {
            public var id: Int
            public var role: String
            public var label: String
            public var frame: Box
        }
        public struct Line: Codable, Sendable, Equatable {
            public var text: String
            public var frame: Box
        }
        public struct Guess: Codable, Sendable, Equatable {
            public var resolver: String
            public var confidence: Double
            public var matched: String
            public var frame: Box
        }
        public struct Reference: Codable, Sendable, Equatable {
            public var kind: String
            public var description: String
            public var element: Int?
            public var pixel: [Double]?
            public var words: String?
            /// Each resolver's best guess, in the order tried.
            public var tried: [Guess]
            /// Where it was placed; nil when nothing was drawn.
            public var drawn: Box?
        }

        public var app: String
        public var window: Box?
        public var pictureSize: [Double]?
        /// The copy the brain got, when smaller: a pixel spot is in its pixels.
        public var sentPictureSize: [Double]?
        public var elements: [Element]
        public var lines: [Line]
        public var references: [Reference]
    }

    /// The record for a log, with the text the turn read off the picture (read again only
    /// if the turn never got that far).
    public static func record(_ log: PointingLog) async -> Record? {
        guard let screen = log.seen else { return nil }
        let scene: Scene
        if let found = log.found { scene = found } else { scene = await Scene.prepare(screen) }
        return record(scene: scene, traces: log.traces, reachedScreen: log.reachedScreen)
    }

    /// `reachedScreen`: whether each trace's mark was drawn; a placed mark whose sentence
    /// was over, or whose turn was stopped, has no `drawn` box. Nil: all placed ones were.
    public static func record(scene: Scene, traces: [Placement.Trace], reachedScreen: [Bool]? = nil) -> Record {
        let screen = scene.screen
        return Record(
            app: screen.app, window: screen.window.map(Record.Box.init),
            pictureSize: screen.pictureSize.map { [$0.width, $0.height] },
            sentPictureSize: screen.forBrain == nil ? nil : screen.sentPictureSize.map { [$0.width, $0.height] },
            elements: screen.elements.map {
                Record.Element(id: $0.id, role: $0.role, label: $0.label, frame: Record.Box($0.frame))
            },
            lines: scene.lines.map { Record.Line(text: $0.text, frame: Record.Box($0.rect)) },
            references: traces.enumerated().map { index, trace in
                let reference = trace.mark.target?.reference ?? MorseLocator.Reference()
                var drawn: Record.Box?
                if case .draw(let placed) = trace.result, reachedScreen?[index] ?? true {
                    drawn = Record.Box(placed.rect)
                }
                return Record.Reference(
                    kind: trace.mark.kind.rawValue, description: reference.description, element: reference.element,
                    pixel: reference.pixel.map { [$0.x, $0.y] }, words: trace.mark.text,
                    tried: trace.located.tried.map {
                        Record.Guess(
                            resolver: $0.resolver, confidence: $0.confidence, matched: $0.matched,
                            frame: Record.Box($0.rect))
                    }, drawn: drawn)
            })
    }

    /// Writes the turn into a new folder under `folder` and trims old ones. Returns the
    /// new folder.
    @discardableResult
    public static func write(_ log: PointingLog, to folder: URL = folder, keep: Int = keep, now: Date = .now) async
        -> URL?
    {
        guard let record = await record(log), let screen = log.seen else { return nil }
        return write(
            record, picture: screen.picture, sent: screen.sentPicture == screen.picture ? nil : screen.sentPicture,
            to: folder, keep: keep, now: now)
    }

    @discardableResult
    public static func write(
        _ record: Record, picture: Data?, sent: Data? = nil, to folder: URL = folder, keep: Int = keep,
        now: Date = .now
    ) -> URL? {
        let stamp = now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true))
            .replacingOccurrences(of: ":", with: "-")
        let turn = folder.appending(path: stamp, directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: turn, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(record).write(to: turn.appending(path: "snapshot.json"))
            if let picture {
                try picture.write(to: turn.appending(path: "picture.jpg"))
                if let drawn = annotate(picture, record: record) {
                    try drawn.write(to: turn.appending(path: "boxes.png"))
                }
            }
            if let sent { try sent.write(to: turn.appending(path: "sent.jpg")) }
        } catch {
            return nil
        }
        trim(folder, keep: keep)
        return turn
    }

    /// Only the newest `keep` turns stay.
    static func trim(_ folder: URL, keep: Int) {
        let turns =
            (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        for old in turns.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }).dropFirst(keep) {
            try? FileManager.default.removeItem(at: old)
        }
    }

    /// The picture with elements (grey), text lines (blue), each resolver's best guess
    /// (yellow) and what was drawn (orange).
    static func annotate(_ picture: Data, record: Record) -> Data? {
        guard let window = record.window?.rect, !window.isEmpty,
            let source = CGImageSourceCreateWithData(picture as CFData, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
            let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let height = CGFloat(image.height)
        let scale = CGFloat(image.width) / window.width
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        func box(_ rect: CGRect, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat, width: CGFloat) {
            context.setStrokeColor(red: r, green: g, blue: b, alpha: 0.9)
            context.setLineWidth(width * scale)
            context.stroke(
                CGRect(
                    x: (rect.minX - window.minX) * scale, y: height - (rect.maxY - window.minY) * scale,
                    width: rect.width * scale, height: rect.height * scale))
        }
        for element in record.elements { box(element.frame.rect, 0.5, 0.5, 0.5, width: 0.5) }
        for line in record.lines { box(line.frame.rect, 0.1, 0.4, 0.95, width: 0.5) }
        for reference in record.references {
            for guess in reference.tried { box(guess.frame.rect, 0.95, 0.8, 0.1, width: 1) }
            if let drawn = reference.drawn { box(drawn.rect, 0.94, 0.33, 0.16, width: 2) }
        }
        guard let annotated = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, annotated, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
