import Foundation
import Synchronization
import Testing

@testable import MorseCore
@testable import MorseModels
@testable import MorseTurnTaking
@testable import MorseVoice

// A hands-free question ends on a 2 s pause, and the answer's first piece is spoken early.

@Suite struct QuestionEndTests {
    /// Feeds 100 ms slices from `from` to `to`; returns the first action and its time.
    func feed(_ end: inout DictationEnd, loud: Bool, from: Double, to: Double) -> (DictationEnd.Action, Double)? {
        for tenth in Int((from * 10).rounded()) + 1...Int((to * 10).rounded()) {
            let time = Double(tenth) / 10
            if let action = end.heard(loudness: loud ? 0.1 : 0.001, at: time) { return (action, time) }
        }
        return nil
    }

    @Test("The room still raises the bar for talking")
    func roomRaisesTheBar() throws {
        #expect(DictationEnd.speakingFloor == 0.004)
        // A noisy room (0.01) still needs twice its level to count as talking.
        #expect(DictationEnd(started: 0, background: 0.01).speaking == 0.02)
        #expect(DictationEnd(started: 0, background: 0.001).speaking == 0.004)
    }

    @Test("After the key, with the room unmeasured, a hum under 0.01 is still a pause, so the turn can end")
    func unmeasuredRoomKeepsTheOldFloor() throws {
        var end = DictationEnd(started: 0, background: 0)
        #expect(end.speaking == Audio.quiet)
        _ = feed(&end, loud: true, from: 0, to: 1)
        // A fan at 0.006: no talking, so the 2 s pause ends it.
        var finished: Double?
        for tenth in 11...40 where finished == nil {
            if end.heard(loudness: 0.006, at: Double(tenth) / 10) == .finish { finished = Double(tenth) / 10 }
        }
        #expect(abs((finished ?? 0) - 3.0) < 0.05)
    }

    @Test("The 2 s rule ends a question")
    func todayUnchanged() {
        var end = DictationEnd(started: 0)
        _ = feed(&end, loud: true, from: 0, to: 2)
        var actions: [DictationEnd.Action] = []
        for tenth in 21...45 {
            if let action = end.heard(loudness: 0.001, at: Double(tenth) / 10) { actions.append(action) }
        }
        #expect(actions.last == .finish)
    }
}

@Suite struct FirstClauseTests {
    @Test("The first piece ends at the first comma after five words; the rest are whole sentences")
    func firstClause() {
        var cutter = Sentences(firstClause: true)
        let text =
            "Large language models predict the next word, one piece at a time, from patterns. They don't look facts up, ever. "
        var pieces: [String] = []
        for character in text { pieces += cutter.add(String(character)) }
        #expect(
            pieces == [
                "Large language models predict the next word,", "one piece at a time, from patterns.",
                "They don't look facts up, ever.",
            ])
    }

    @Test("A comma too early (\"Sure, …\") or inside a number doesn't cut it")
    func tooEarly() {
        var cutter = Sentences(firstClause: true)
        var pieces: [String] = []
        for character in "Sure, it costs about 1,500 dollars a year. " { pieces += cutter.add(String(character)) }
        #expect(pieces == ["Sure, it costs about 1,500 dollars a year."])
    }

    @Test("Off, the first sentence waits for its end as before")
    func off() {
        var cutter = Sentences()
        var pieces: [String] = []
        for character in "Large language models predict the next word, one piece at a time. " {
            pieces += cutter.add(String(character))
        }
        #expect(pieces == ["Large language models predict the next word, one piece at a time."])
    }
}

/// Records each request and answers 200 with nothing.
private final class Recording: HTTP {
    let requests = Mutex<[URLRequest]>([])
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.withLock { $0.append(request) }
        return (Data(), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

@Suite struct WarmupTests {
    @Test("Warming up sends one HEAD to the provider's root: no path, no key, no body")
    func headOnly() async throws {
        let http = Recording()
        let took = await Warmup.connect(to: URL(string: "https://api.openai.com/v1")!, http: http)
        #expect(took != nil)
        let request = try #require(http.requests.withLock { $0.first })
        #expect(request.httpMethod == "HEAD")
        #expect(request.url?.absoluteString == "https://api.openai.com/")
        #expect(request.httpBody == nil)
        #expect(request.allHTTPHeaderFields?.isEmpty ?? true)
    }

    @Test("Only https addresses are warmed: never a plain-text one")
    func httpsOnly() async {
        let http = Recording()
        #expect(await Warmup.connect(to: URL(string: "http://localhost:1234/v1")!, http: http) == nil)
        #expect(http.requests.withLock { $0.isEmpty })
    }

    @MainActor @Test("Only a cloud brain has an address to warm; reading it needs no key")
    func whichAddress() {
        let defaults = UserDefaults(suiteName: "warmup-\(UUID().uuidString)")!
        let settings = AssistantSettings(defaults: defaults)
        settings.brain = .cloud
        settings.cloud = .anthropic
        #expect(settings.warmupURL?.host == "api.anthropic.com")
        settings.cloud = .openAI
        #expect(settings.warmupURL?.host == "api.openai.com")
        settings.brain = .local
        #expect(settings.warmupURL == nil)
    }
}
