import AppKit
import Carbon

/// The key that types "v" with ⌘ held on the current keyboard layout, for
/// pressing ⌘V. On QWERTY it's key code 9; on Dvorak key 9 types "." and
/// macOS would read ⌘., so the key is looked up. Layouts like "Dvorak –
/// QWERTY ⌘" switch to QWERTY while ⌘ is held, which the lookup sees because
/// it asks with ⌘ down. Looked up once, and again when the input source changes.
@MainActor
package enum PasteKey {
    /// "V on QWERTY layouts": used when no key on the layout types "v".
    nonisolated static let fallback: CGKeyCode = 9

    private static var cached: CGKeyCode?
    private static var watching = false

    static var current: CGKeyCode {
        watch()
        if let cached { return cached }
        let found = lookUp() ?? fallback
        cached = found
        return found
    }

    /// The first key code, of the 128 a Mac keyboard has, that `types` says types "v".
    nonisolated static func keyCode(typing letter: Character, _ types: (CGKeyCode) -> String?) -> CGKeyCode? {
        (0..<128).map(CGKeyCode.init).first { types($0)?.lowercased() == String(letter) }
    }

    /// Drops the cached key when the user switches keyboard layout.
    private static func watch() {
        guard !watching else { return }
        watching = true
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated { cached = nil }
        }
    }

    package static func lookUp(_ character: Character = "v") -> CGKeyCode? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
            let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        return data.withUnsafeBytes { bytes -> CGKeyCode? in
            guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
            let keyboard = UInt32(LMGetKbdType())
            // UCKeyTranslate takes the Carbon modifier bits shifted down by 8.
            let command = UInt32((cmdKey >> 8) & 0xFF)
            return keyCode(typing: character) { code in
                var deadKeys: UInt32 = 0
                var length = 0
                var characters = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(
                    layout, code, UInt16(kUCKeyActionDown), command, keyboard,
                    OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, characters.count, &length, &characters)
                guard status == noErr, length > 0 else { return nil }
                return String(utf16CodeUnits: characters, count: length)
            }
        }
    }
}
