import CoreGraphics
import Foundation
import ImageIO
import MorseCore
import Vision

/// A line of text read off the window's picture, and where each of its words is.
public struct TextLine: Sendable, Equatable {
    public struct Word: Sendable, Equatable {
        /// Folded (`Matching.words`).
        public var text: String
        public var rect: CGRect

        public init(_ text: String, _ rect: CGRect) {
            self.text = text
            self.rect = rect
        }
    }

    /// As recognized. Screen content: the debug snapshot may keep it, logs never.
    public var text: String
    /// Global points, top-left origin, like Accessibility's frames.
    public var rect: CGRect
    public var words: [Word]

    public init(_ text: String, _ rect: CGRect, words: [Word] = []) {
        self.text = text
        self.rect = rect
        self.words = words
    }
}

/// On-device text recognition (Apple's Vision) on the picture Morse took of the window:
/// exact boxes for text Accessibility can't place, like a terminal's lines, web pages in
/// some apps, and text inside images (docs/adr/0032-the-talker-talks-the-locator-locates-marks-name.md).
/// Nothing leaves the Mac.
public enum TextRecognizer {
    /// The lines in `picture` (JPEG or PNG), in screen points for a window at `window`.
    /// Empty when the picture can't be read. Takes about 100–200 ms on a window's picture:
    /// run it while the brain thinks.
    public static func lines(in picture: Data, window: CGRect) -> [TextLine] {
        guard let source = CGImageSourceCreateWithData(picture as CFData, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return [] }
        return lines(in: image, window: window)
    }

    public static func lines(in image: CGImage, window: CGRect) -> [TextLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Screen text is names and code as often as sentences: no guessing at words.
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } catch {
            return []
        }
        func screen(_ box: CGRect) -> CGRect {
            // Vision: 0–1, bottom-left origin. Screen: points, top-left.
            CGRect(
                x: window.minX + box.minX * window.width, y: window.minY + (1 - box.maxY) * window.height,
                width: box.width * window.width, height: box.height * window.height)
        }
        var lines: [TextLine] = []
        for observation in request.results ?? [] {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let string = candidate.string
            // Each word as `Matching.words` cuts it, boxed by its own characters: "Model.swift:42"
            // is three words with three boxes, though Vision calls it one.
            var words: [TextLine.Word] = []
            for range in tokens(string) {
                guard let box = try? candidate.boundingBox(for: range)?.boundingBox else { continue }
                for folded in Matching.words(String(string[range])) { words.append(TextLine.Word(folded, screen(box))) }
            }
            lines.append(TextLine(string, screen(observation.boundingBox), words: words))
        }
        return joined(lines)
    }

    /// The ranges of the runs of letters and digits in `string`, the way `Matching.words`
    /// splits it (apostrophes join).
    static func tokens(_ string: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var start: String.Index?
        var index = string.startIndex
        while index < string.endIndex {
            let character = string[index]
            let joins = character == "'" || character == "’"
            if character.isLetter || character.isNumber || (joins && start != nil) {
                if start == nil { start = index }
            } else if let open = start {
                ranges.append(open..<index)
                start = nil
            }
            index = string.index(after: index)
        }
        if let open = start { ranges.append(open..<string.endIndex) }
        return ranges
    }

    /// Pieces of one visual line put back together. Vision splits code and terminal text
    /// into fragments ("struct" and "User {"), and a phrase across them must still match.
    /// Pieces join when they share a row and the gap between them is under two line heights.
    public static func joined(_ pieces: [TextLine]) -> [TextLine] {
        var lines: [TextLine] = []
        for piece in pieces.sorted(by: { ($0.rect.midY, $0.rect.minX) < ($1.rect.midY, $1.rect.minX) }) {
            if let index = lines.lastIndex(where: { line in
                let height = max(line.rect.height, piece.rect.height)
                let overlap = min(line.rect.maxY, piece.rect.maxY) - max(line.rect.minY, piece.rect.minY)
                let gap = piece.rect.minX - line.rect.maxX
                return overlap >= 0.6 * min(line.rect.height, piece.rect.height) && gap >= -2 && gap <= 2 * height
            }) {
                lines[index].text += " " + piece.text
                lines[index].rect = lines[index].rect.union(piece.rect)
                lines[index].words += piece.words
            } else {
                lines.append(piece)
            }
        }
        return lines
    }
}
