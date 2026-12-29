import AppKit
import Testing

@testable import MorseDictation
@testable import MorseMacPaste
@testable import MorseModelCore
@testable import MorseModels

/// What Morse does with text going into a password field, or said while macOS had
/// secure input on (docs/security/threat-model.md).
@Suite("Passwords and secure input")
struct SecretTextTests {
    @Test("Never sent to a cleanup provider, switch on or off")
    func neverCleaned() {
        #expect(Mode.next(cleanupOn: true, secret: false) == .clean)
        #expect(Mode.next(cleanupOn: true, secret: true) == .dictate)
        #expect(Mode.next(cleanupOn: false, secret: true) == .dictate)
        #expect(Mode.next(cleanupOn: false, secret: false) == .dictate)
    }

    @Test("Marked concealed on the clipboard, as password managers mark a password")
    func concealedOnClipboard() {
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
        #expect(Inserter.markers(concealed: true).contains(concealed))
        #expect(Inserter.markers(concealed: true).contains(transient))
        #expect(!Inserter.markers(concealed: false).contains(concealed))
        #expect(Inserter.markers(concealed: false).contains(transient))
    }

    @Test("Every dictation stays off Universal Clipboard, password or not")
    func thisMacOnly() {
        #expect(Inserter.contentsOptions.contains(.currentHostOnly))
    }

    @Test("Put on a pasteboard with every marker")
    @MainActor func markersWritten() {
        let board = NSPasteboard(name: NSPasteboard.Name("morse-test-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        Inserter.put("hunter2", on: board, concealed: true)
        #expect(board.string(forType: .string) == "hunter2")
        for marker in Inserter.markers(concealed: true) {
            #expect(board.types?.contains(marker) == true)
        }
    }
}

@Suite("Cleanup replies can't hide anything")
struct HiddenCharacterTests {
    @Test(
        "A reply that adds a line break, an escape code or an invisible character isn't pasted",
        arguments: [
            "git status\nrm -rf build",
            "git status\r",
            "git status \u{1B}[2K",
            "git sta\u{200B}tus",
            "git status \u{202E}build",
            "git status\u{2028}build",
        ])
    func hiddenAdded(reply: String) {
        #expect(Pipeline.addsHidden(reply, to: "git status build"))
    }

    @Test(
        "Ordinary cleanup, and line breaks that were said, are fine",
        arguments: [
            ("so um git status", "So git status."),
            ("first line\nsecond line", "First line.\nSecond line."),
            ("tab\there", "Tab\there."),
            ("café naïve", "Café, naïve."),
        ])
    func ordinary(said: String, cleaned: String) {
        #expect(!Pipeline.addsHidden(cleaned, to: said))
    }
}

@Suite("Cleanup's connection")
struct CleanupConnectionTests {
    @Test("Keeps nothing on disk and sends no cookies")
    func keepsNothing() {
        let configuration = URLSession.cleanup.configuration
        #expect(configuration.urlCache == nil)
        #expect(configuration.httpCookieStorage == nil)
        #expect(!configuration.httpShouldSetCookies)
        #expect(configuration.httpCookieAcceptPolicy == .never)
    }

    @Test("Never follows a redirect, so the text and key can't be sent on to another host")
    func refusesRedirects() async throws {
        // Never fetched: the delegate is asked directly.
        let from = URL(string: "https://api.openai.com/v1/chat/completions")!
        let to = URLRequest(url: URL(string: "https://elsewhere.example/v1/chat/completions")!)
        let response = try #require(HTTPURLResponse(url: from, statusCode: 307, httpVersion: nil, headerFields: nil))
        let task = URLSession.cleanup.dataTask(with: from)
        let next = await RefuseRedirects().urlSession(
            URLSession.cleanup, task: task, willPerformHTTPRedirection: response, newRequest: to)
        #expect(next == nil)
        #expect(URLSession.cleanup.delegate is RefuseRedirects)
    }
}
