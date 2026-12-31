import AppKit
import Synchronization

/// Fonts already made. Building one with Allo's features costs a new Core Text font each time,
/// and a view asks again for every piece of text it draws.
final class FontCache: Sendable {
    /// Everything a font is made from. Text size and Bold Text arrive as a different size or weight.
    struct Key: Hashable {
        let name: String
        let size: CGFloat
        var roundedWeight: CGFloat?
        let figures: MorseTypeface.Figures
    }

    private struct Made: @unchecked Sendable {
        // @unchecked: a font never changes once made, and AppKit allows using one from any thread.
        let font: NSFont
    }

    private let limit: Int
    private let fonts = Mutex<[Key: Made]>([:])

    /// Morse uses a few dozen fonts. The limit only matters if sizes keep changing.
    init(limit: Int = 128) { self.limit = limit }

    var count: Int { fonts.withLock { $0.count } }

    /// A missing face isn't kept, so it's looked for again next time.
    func font(_ key: Key, make: () -> NSFont?) -> NSFont? {
        if let made = fonts.withLock({ $0[key] }) { return made.font }
        guard let made = make().map(Made.init) else { return nil }
        fonts.withLock {
            if $0.count >= limit { $0.removeAll(keepingCapacity: true) }
            $0[key] = made
        }
        return made.font
    }
}
