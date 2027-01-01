import MorseContext
import MorseCore
import MorseShell
import Testing

@testable import MorseDictation

@Suite struct TakeQueueTests {
    @MainActor @Test("A password or either secure app stays private through a route change and release")
    func privacy() {
        let a = FrontApp(name: "First", bundleID: nil, pid: 41)
        let b = FrontApp(name: "Second", bundleID: nil, pid: 72)
        for holder: Int32? in [41, 72, nil] {
            let take = TakePrivacy(front: a)
            let released = take
            #expect(take.check(current: b, passwordField: holder == nil, secureInput: { $0?.pid == holder }))
            #expect(released.check(current: a, passwordField: false, secureInput: { _ in false }))
            #expect(take.front == a)
        }
        let next = TakePrivacy(front: b)
        #expect(!next.check(current: a, passwordField: false, secureInput: { $0?.pid == 99 }))
    }

    @MainActor @Test("A private switch or unknown target still blocks paste after focus returns")
    func privateTarget() {
        let chat = FrontApp(name: "Chat", bundleID: nil, pid: 41)
        let login = FrontApp(name: "Login", bundleID: nil, pid: 72)
        for current: FrontApp? in [login, nil, chat] {
            for privateAtStart in [true, false] {
                let take = TakePrivacy(front: chat)
                _ = take.check(current: chat, passwordField: privateAtStart, secureInput: { _ in false })
                _ = take.check(
                    current: current, passwordField: current == nil, secureInput: { $0?.pid == current?.pid })
                #expect(take.check(current: chat, passwordField: false, secureInput: { _ in false }))
                let target = PasteTarget(
                    pid: take.pastePID, secureInput: take.secret, passwordField: take.passwordField)
                let result = target.decision(frontPID: chat.pid, allowed: true)
                #expect(result == (current == chat ? .paste(41, concealed: true) : .discard(.privatePasteStopped)))
            }
        }
    }

    @Test("One take at a time: the next starts once this one is done, and late or repeated callbacks change nothing")
    func oneAtATime() {
        var takes = TakeQueue<String>()
        #expect(takes.begin() == 1)
        #expect(takes.begin() == nil)
        takes.release(1)
        // Still draining the recorder's tail.
        #expect(takes.awaitingAudio(1))
        #expect(takes.begin() == nil)
        #expect(takes.next() == nil)
        takes.supply("first", for: 1)
        takes.supply("duplicate", for: 1)
        #expect(!takes.awaitingAudio(1))
        #expect(takes.next() == "first")
        // Processing: a repeated callback can't hand it back.
        #expect(!takes.awaitingAudio(1))
        takes.supply("again", for: 1)
        #expect(takes.next() == nil)
        #expect(takes.begin() == nil)
        takes.remove(1)
        #expect(takes.isEmpty)
        takes.supply("late", for: 1)
        #expect(takes.next() == nil)

        // A cancelled take frees the mic at once; its late audio is ignored.
        #expect(takes.begin() == 2)
        let cancelled = takes.remove(2)
        #expect(cancelled)
        takes.release(2)
        takes.supply("cancelled", for: 2)
        #expect(takes.isEmpty)
        #expect(takes.begin() == 3)
        let removedAgain = takes.remove(2)
        #expect(!removedAgain)

        // The mic fails after the key came up: the take is dropped before its audio arrives.
        takes.release(3)
        let failed = takes.remove(3)
        #expect(failed)
        takes.supply("failed", for: 3)
        #expect(takes.isEmpty)
        #expect(takes.next() == nil)
        #expect(takes.begin() == 4)
    }

    @Test("A microphone that broke off leaves only part of a take, whichever way that was noticed")
    func partial() {
        for (stalled, hole) in [(false, false), (true, false), (false, true), (true, true)] {
            var takes = TakeQueue<String>()
            #expect(takes.begin() == 1)
            takes.release(1, stalled: stalled)
            takes.supply("words", for: 1, hole: hole)
            #expect(takes.isPartial == (stalled || hole))
            #expect(takes.next() == "words")
            #expect(takes.processing == 1)
            takes.remove(1)
            #expect(!takes.isPartial && takes.begin() == 2)
        }
    }
}
