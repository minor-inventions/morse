import AppKit
import Synchronization
import Testing

@testable import MorseDo

@Suite struct DriveGestureTests {
    @Test func classification() {
        #expect(DriveGesture(.mouseMoved, tag: nil) == .movement)
        #expect(DriveGesture(.keyDown, tag: 0, keyCode: 53) == nil)
        #expect(DriveGesture(.mouseMoved, tag: morseInputTag) == nil)
        for type: NSEvent.EventType in [
            .leftMouseDown, .otherMouseDown, .rightMouseDown,
            .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .scrollWheel, .keyDown,
        ] {
            #expect(DriveGesture(type, tag: 0) == .takeover)
            #expect(DriveGesture(type, tag: morseInputTag) == nil)
        }
    }

    @Test(
        "A late monitor or a covering window cannot turn a move into a stale click",
        arguments: ["cursor", "covered", "matching"])
    func liveTarget(_ scenario: String) async throws {
        let target = CuaWindowRef(pid: 1, id: 2, bounds: .zero)
        let start = CGPoint(x: 20, y: 30)
        let posted = Mutex<[CGEventType]>([])
        let replies = RunReplies()
        replies.pointerTarget = target
        let input = DriveInput(
            calls: DriveCalls(
                topmost: { _ in scenario == "covered" ? nil : target },
                cursor: { scenario == "cursor" ? .zero : start }, pause: { _ in },
                post: { event, _ in posted.withLock { $0.append(event.type) } }))
        do {
            try await RunReplies.$current.withValue(replies) {
                try await input.click(at: start, button: .left, count: 1)
            }
            #expect(scenario == "matching")
        } catch let refusal as StepRefusal {
            #expect(!refusal.inputPosted)
            #expect(scenario != "matching")
        }
        let expected: [CGEventType] =
            scenario == "matching" ? [.mouseMoved, .leftMouseDown, .leftMouseUp] : [.mouseMoved]
        #expect(posted.withLock { $0 } == expected)
    }

    @Test("A displaced drag releases at the user's location without pulling back")
    func dragRelease() async throws {
        let start = CGPoint(x: 20, y: 30)
        let actual = CGPoint(x: 52, y: 21)
        let posted = Mutex<[CGPoint]>([])
        let input = DriveInput(
            calls: DriveCalls(
                cursor: { posted.withLock { $0.count >= 2 } ? actual : start }, pause: { _ in },
                post: { event, _ in posted.withLock { $0.append(event.location) } }))
        do {
            try await input.drag(from: start, to: .zero)
            Issue.record("drag continued")
        } catch let refusal as StepRefusal {
            #expect(refusal.inputPosted)
        }
        #expect(posted.withLock { $0 } == [start, start, actual])
    }

    @Test(arguments: ["click", "held", "double", "drag", "scroll", "key", "typing"])
    func yield(_ action: String) async throws {
        let replies = RunReplies()
        let posted = Mutex<[CGEventType]>([])
        let start = CGPoint(x: 20, y: 30)
        let input = DriveInput(
            calls: DriveCalls(
                pause: { _ in },
                post: { event, _ in
                    #expect(event.getIntegerValueField(.eventSourceUserData) == morseInputTag)
                    posted.withLock { $0.append(event.type) }
                    if event.type != .mouseMoved || action == "click" || action == "scroll" {
                        _ = replies.moved()
                    }
                }))
        try await RunReplies.$current.withValue(replies) {
            do {
                switch action {
                case "drag": try await input.drag(from: start, to: .zero)
                case "scroll": try await input.scroll(at: start, dx: 0, dy: 1)
                case "key": try await input.press(KeyChord([.command], "a"), pid: nil)
                case "typing": try await input.type("first\nsecond", pid: nil)
                default: try await input.click(at: start, button: .left, count: action == "held" ? 1 : 2)
                }
                #expect(action == "key")
            } catch let refusal as StepRefusal {
                #expect(refusal.inputPosted == (["held", "double", "drag", "typing"].contains(action)))
            }
        }
        let expected: [CGEventType] =
            switch action {
            case "key", "typing": [.keyDown, .keyUp]
            case "held", "double", "drag": [.mouseMoved, .leftMouseDown, .leftMouseUp]
            default: [.mouseMoved]
            }
        #expect(posted.withLock { $0 } == expected)
    }
}
