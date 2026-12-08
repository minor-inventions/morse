import CoreGraphics
import Testing

@testable import MorseInsert

@Suite struct PasteKeyTests {
    /// Key 9 and the key that types "v" on each layout, with ⌘ held.
    private let qwerty: [CGKeyCode: String] = [0: "a", 9: "v", 47: "."]
    private let dvorak: [CGKeyCode: String] = [0: "a", 9: ".", 47: "v"]

    @Test("QWERTY: ⌘V is key 9")
    func qwertyKey() {
        #expect(PasteKey.keyCode(typing: "v") { qwerty[$0] } == 9)
    }

    @Test("Dvorak: ⌘V is the key that types v, not key 9 (which would be ⌘.)")
    func dvorakKey() {
        #expect(PasteKey.keyCode(typing: "v") { dvorak[$0] } == 47)
    }

    @Test("A layout where ⌘ gives a capital still finds it")
    func capital() {
        #expect(PasteKey.keyCode(typing: "v") { $0 == 12 ? "V" : nil } == 12)
    }

    @Test("No key types v (a non-Latin layout): nil, so Morse falls back to key 9")
    func none() {
        #expect(PasteKey.keyCode(typing: "v") { _ in "ж" } == nil)
        #expect(PasteKey.fallback == 9)
    }

    @Test("This Mac's layout gives a real key code")
    @MainActor func thisMac() {
        #expect(PasteKey.current < 128)
    }
}
