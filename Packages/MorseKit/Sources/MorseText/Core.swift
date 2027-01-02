import Foundation
import MorseTextCore

/// Calls into the Blood core (`Core/src/cabi.blood` says how results are laid out).
enum Core {
    /// Runs `call` with a buffer for its result, again with a larger one if it didn't fit. Nil if
    /// the core failed: callers then leave the text as it was, so nothing said is ever lost.
    static func result(
        _ name: StaticString, room: Int, _ call: (UnsafeMutablePointer<UInt8>, Int) -> UInt64
    ) -> Result? {
        var room = room
        while true {
            var size = 0
            let bytes = [UInt8](unsafeUninitializedCapacity: room) { buffer, count in
                size = Int(call(buffer.baseAddress!, room))
                count = min(size, room)
            }
            if size == 0 {
                // The code only: the message could quote what was said.
                NSLog("Morse core: \(name) failed with \(morse_blood_last_trap_code())")
                return nil
            }
            if size <= room { return Result(bytes: bytes[...]) }
            room = size
        }
    }

    /// `body` with the UTF-8 of `text`.
    static func with<R>(_ text: String, _ body: (UnsafePointer<UInt8>?, Int) -> R) -> R {
        var text = text
        return text.withUTF8 { body($0.baseAddress, $0.count) }
    }

    /// Reads a result from the front.
    struct Result {
        var bytes: ArraySlice<UInt8>

        mutating func number() -> Int {
            defer { bytes = bytes.dropFirst(4) }
            return bytes.prefix(4).reversed().reduce(0) { $0 << 8 | Int($1) }
        }

        mutating func string() -> String {
            let size = number()
            defer { bytes = bytes.dropFirst(size) }
            return String(decoding: bytes.prefix(size), as: UTF8.self)
        }

        mutating func span() -> Range<Int> {
            let start = number()
            return start..<number()
        }

        mutating func list<T>(_ item: (inout Result) -> T) -> [T] {
            (0..<number()).map { _ in item(&self) }
        }
    }
}

extension [UInt8] {
    mutating func add(_ number: Int) {
        Swift.withUnsafeBytes(of: UInt32(number).littleEndian) { append(contentsOf: $0) }
    }

    mutating func add(_ string: String) {
        var string = string
        string.withUTF8 {
            add($0.count)
            append(contentsOf: $0)
        }
    }
}

/// Summary requests use the emphasis on speech. Private notes never cross this bridge.
package enum HighlightPrompt {
    package static func prefix(strength: UInt64) -> String {
        var result = Core.result("highlight prefix", room: 32) { morse_text_highlight_prefix(strength, $0, $1) }
        return result?.string() ?? ""
    }

    package static func guidance(keep: Bool) -> String {
        var result = Core.result("highlight guidance", room: 192) {
            morse_text_highlight_guidance(keep ? 1 : 0, $0, $1)
        }
        return result?.string() ?? ""
    }

    package static func stripMarkers(_ reply: String) -> String {
        var result = Core.with(reply) { text, size in
            Core.result("highlight strip", room: size + 4) { morse_text_highlight_strip(text, size, $0, $1) }
        }
        return result?.string() ?? reply
    }
}
