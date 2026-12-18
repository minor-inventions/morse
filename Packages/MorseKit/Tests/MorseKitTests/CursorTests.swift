import AppKit
import MorseContext
import QuartzCore
import Testing

@testable import MorseDo
@testable import MorseOverlay

@Suite struct CursorTests {
    private let screen = CGRect(x: 0, y: 0, width: 800, height: 600)
    private let target = CGRect(x: 150, y: 260, width: 80, height: 24)

    @Test("Guide can point up close or from afar. Only a drag carries a magnet.")
    func tools() throws {
        for (intent, tool): (CursorPlan.Intent, CursorPlan.Tool) in [
            (.point, .hand), (.indicate, .laser), (.tap, .hand), (.carry, .magnet),
            (.read(CGSize(width: 120, height: 36)), .lens),
        ] {
            let plan = try #require(CursorPlan.choose(for: target, in: screen, avoiding: [], intent: intent))
            #expect(plan.tool == tool)
            #expect(!target.contains(plan.hand) && !target.contains(plan.face))
            #expect(screen.contains(plan.tip) && screen.contains(plan.face))
        }
    }

    @Test("The beam can cross a narrow gap the face won't fit through")
    func crowded() throws {
        let busy = [
            CGRect(x: 0, y: 0, width: 800, height: 265), CGRect(x: 0, y: 279, width: 800, height: 321),
            CGRect(x: 0, y: 265, width: 150, height: 14),
        ]
        let opening = busy.map { $0.intersection(CGRect(x: 0, y: 0, width: 265, height: 600)) }
        let plan = try #require(CursorPlan.choose(for: target, in: screen, avoiding: opening, intent: .point))
        #expect(plan.tool == .laser)
        #expect(target.contains(plan.tip))
        #expect(plan.out == CGVector(dx: 1, dy: 0))
        #expect(CursorPlan.choose(for: target, in: screen, avoiding: [screen], intent: .point) == nil)
        #expect(CursorPlan.choose(for: target, in: target, avoiding: [], intent: .carry) == nil)
    }

    @Test("A short control beneath a picture coordinate does not block its own beam")
    func pixel() throws {
        let rect = CGRect(x: 255, y: 130, width: 32, height: 32)
        let bar = CGRect(x: 120, y: 138, width: 300, height: 16)
        let plan = try #require(CursorPlan.choose(for: rect, in: screen, avoiding: [bar], intent: .indicate))
        #expect(plan.tool == .laser)
        #expect(plan.tip == CGPoint(x: 271, y: 146))
        #expect(!bar.contains(plan.hand))
    }

    @Test("Even when a hand fits, a picture spot needs an exact tip")
    func pixelWithoutBeam() throws {
        let bounds = CGRect(x: 0, y: 0, width: 166, height: 166)
        let pixel = CGPoint(x: 83, y: 83)
        let box = SafetyGate.spot(pixel)
        #expect(CursorPlan.choose(for: box, in: bounds, avoiding: [], intent: .point)?.tool == .hand)
        let plan = try #require(CursorPlan.choose(for: box, in: bounds, avoiding: [], intent: .indicate))
        #expect(plan.tool == .compact)
        #expect(plan.tip == pixel)
    }

    @Test("A magnet stays on the same side over the midline and flips at the edge")
    func magnet() throws {
        let right = CGVector(dx: 1, dy: 0)
        let plan = try #require(
            CursorPlan.choose(
                for: target.offsetBy(dx: 400, dy: 0), in: screen, avoiding: [], intent: .carry, preferred: right))
        #expect(plan.out == right)
        let edge = try #require(
            CursorPlan.choose(
                for: target.offsetBy(dx: 570, dy: 0), in: screen, avoiding: [], intent: .carry, preferred: right))
        #expect(edge.out != right)
    }

    @Test("A lens shows only a short control label, never field contents")
    func reading() throws {
        func found(_ role: String, label: String, secure: Bool = false) throws -> Pointing {
            let control = AppControl(number: 1, role: role, label: label, value: "typed", frame: target, secure: secure)
            return try Pointing.find(
                GuideMark(.highlight, .control(1), text: "injected"), on: Sight(app: "Test", controls: [control]))
        }
        #expect(try found("button", label: "Export").text == "Export")
        #expect(try found("text field", label: "Address").text == nil)
        #expect(try found("link", label: String(repeating: "A", count: 19)).text == nil)
        #expect(throws: StepRefusal.self) { try found("button", label: "Secret", secure: true) }
    }

    @Test("Only tagged events draw, and a drop stays distinct from a click even if no drag was drawn")
    func ownEvents() throws {
        for type: CGEventType in [.leftMouseUp, .leftMouseDragged, .rightMouseUp, .mouseMoved] {
            let event = try #require(
                CGEvent(
                    mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: 35, y: 47),
                    mouseButton: .left))
            #expect(DriveFeedback(event, dropping: false) == nil)
            event.setIntegerValueField(.eventSourceUserData, value: morseInputTag)
            if type == .leftMouseUp {
                #expect(DriveFeedback(event, dropping: false)?.kind == .tap)
                #expect(DriveFeedback(event, dropping: true)?.kind == .drop)
            } else if type == .leftMouseDragged {
                #expect(DriveFeedback(event, dropping: false)?.kind == .drag)
            } else {
                #expect(DriveFeedback(event, dropping: false) == nil)
            }
        }
    }
}

@Suite @MainActor struct CursorLayerTests {
    let screen = CGRect(x: 0, y: 0, width: 800, height: 600)
    let target = CGRect(x: 150, y: 260, width: 80, height: 24)

    @Test("Allow a final click but discard a result if takeover or cancellation wins the privacy check")
    func lifecycle() async throws {
        let event = try #require(
            CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: .zero, mouseButton: .left))
        event.setIntegerValueField(.eventSourceUserData, value: morseInputTag)
        let click = try #require(DriveFeedback(event, dropping: false))
        let session = AgentSession()
        for phase: AgentSession.Phase in [.finished(nil), .stopped("Takeover"), .failed("Error"), .idle] {
            session.preview(.acting("Click"))
            let stream = AsyncStream<DriveFeedback> {
                $0.yield(click); $0.finish()
            }
            var kinds: [DriveFeedback.Kind] = []
            await DriveFeedback.consume(
                stream, session: session, now: { click.posted },
                allowed: {
                    await Task.yield()
                    session.preview(phase)
                    return true
                }, draw: { if let kind = $0?.kind { kinds.append(kind) } })
            #expect(kinds == (phase == .finished(nil) ? [.tap] : []))
        }
        session.preview(.acting("Click"))
        let cancelled = Task {
            let stream = AsyncStream<DriveFeedback> {
                $0.yield(click); $0.finish()
            }
            await DriveFeedback.consume(
                stream, session: session, now: { click.posted },
                allowed: {
                    withUnsafeCurrentTask { $0?.cancel() }
                    return true
                }, draw: { _ in Issue.record("Stale feedback after cancellation") })
        }
        await cancelled.value
    }

    @Test("A single Esc suppresses feedback while armed, then the same listener accepts a fresh drag")
    func resume() async throws {
        let event = try #require(
            CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: .zero, mouseButton: .left)
        )
        event.setIntegerValueField(.eventSourceUserData, value: morseInputTag)
        let drag = try #require(DriveFeedback(event, dropping: false))
        let session = AgentSession()
        session.preview(.acting("Drag"))
        session.escape()
        let stream = AsyncStream<DriveFeedback> { sink in
            for _ in 0..<3 { sink.yield(drag) }
            sink.finish()
        }
        var drawn: [DriveFeedback.Kind?] = []
        await DriveFeedback.consume(
            stream, session: session,
            now: { drag.posted.advanced(by: drawn.count == 2 ? .milliseconds(200) : .zero) },
            allowed: { true },
            draw: {
                drawn.append($0?.kind)
                if drawn.count == 1 { session.preview(.acting("Drag"), escapeArmed: false) }
            })
        #expect(drawn == [nil, .drag, nil])
    }

    @Test("The confirmation ring stays plain. Guide adds one companion when there is room.")
    func ring() {
        var circle = Placed(.circle, target)
        let countdown = DrawnMark(circle, at: target, in: screen, style: .morse, scale: 2)
        circle.assisted = true
        let guide = DrawnMark(circle, at: target, in: screen, style: .morse, scale: 2)
        #expect(countdown.parts.count == 2)
        #expect(guide.parts.count == 4)
        let tight = DrawnMark(circle, at: target, in: screen, avoid: [screen], style: .morse, scale: 2)
        #expect(tight.parts.count == 2)
    }

    @Test("A reading lens leaves the control untinted. The wash still marks it when the lens cannot fit.")
    func readingLens() {
        let mark = Placed(.highlight, target, text: "Export")
        let clear = DrawnMark(mark, at: target, in: screen, style: .morse, scale: 2)
        #expect(clear.parts.count == 2)
        #expect(clear.root.sublayers?.contains { ($0 as? CAShapeLayer)?.fillColor == MarkStyle.morse.wash } == false)

        let tight = DrawnMark(mark, at: target, in: screen, avoid: [screen], style: .morse, scale: 2)
        #expect(tight.parts.count == 1)
        let wash = tight.root.sublayers?.first as? CAShapeLayer
        #expect(wash?.fillColor == MarkStyle.morse.wash)
    }

    @Test("The same control can be pointed out precisely without shining through its label")
    func aim() throws {
        var point = Placed(.point, target)
        func plan() throws -> CursorPlan {
            let mark = DrawnMark(point, at: target, in: screen, style: .morse, scale: 2)
            return try #require(mark.companion?.plan)
        }
        #expect(try plan().tool == .hand)
        point.aim = .precise
        let edge = try plan()
        #expect(edge.tool == .laser)
        #expect(target.contains(edge.tip))
        #expect(!target.insetBy(dx: 3, dy: 3).contains(edge.tip))
        point.aim = .pixel
        #expect(try plan().tip == CGPoint(x: target.midX, y: target.midY))
    }

    @Test("A blocked laser keeps the compact tip on the requested pixel, even across a 32 pt safety box")
    func densePixels() throws {
        let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let pixel = CGPoint(x: 950, y: 520)
        let box = SafetyGate.spot(pixel)
        let point = MorseOverlay.Mark(.point)
        let secret = CGRect(x: pixel.x + 60, y: pixel.y, width: 10, height: 10)
        #expect(Placement(window: display, secrets: [secret]).place(point, on: box) == nil)
        for width: CGFloat in [16, 24] {
            let key = CGRect(x: pixel.x - width / 2, y: pixel.y - width / 2, width: width, height: width)
            var keys = [CGRect]()
            let pitch = width + 4
            for y in -2...2 {
                for x in -2...2 {
                    keys.append(key.offsetBy(dx: CGFloat(x) * pitch, dy: CGFloat(y) * pitch))
                }
            }
            let placement = Placement(window: display, others: keys)
            guard case .draw(var placed) = placement.place(point, on: box) else {
                Issue.record("The picture spot should be drawable")
                return
            }
            #expect(placed.rect.size == CGSize(width: 32, height: 32))
            placed.aim = .pixel
            let mark = DrawnMark(placed, at: placed.rect, in: display, avoid: placed.avoid, style: .morse, scale: 2)
            let motion = try #require(mark.companion)
            #expect(motion.plan.tool == .compact)
            #expect(motion.plan.tip == pixel)
            let body = try #require(motion.face as? CAShapeLayer)
            for reduced in [false, true] {
                mark.pose(at: 1, reduceMotion: reduced)
                let path = try #require(body.path)
                var tip: CGPoint?
                path.applyWithBlock { element in
                    if tip == nil, element.pointee.type == .addCurveToPoint { tip = element.pointee.points[2] }
                }
                let local = try #require(tip)
                let actual = CGPoint(x: body.position.x + local.x, y: body.position.y + local.y)
                #expect(hypot(actual.x - pixel.x, actual.y - pixel.y) < 0.001)
                #expect(keys[12].contains(actual))
            }
        }
    }

    @Test("A laser has a single spot. Reduced motion fades the finished mark in place.")
    func spot() {
        var point = Placed(.point, target)
        point.aim = .pixel
        let arrow = DrawnMark(point, at: target, in: screen, style: .morse, scale: 2)
        #expect(arrow.root.sublayers?.last?.position == CGPoint(x: target.midX, y: target.midY))
        #expect(arrow.parts.count == 4)
        arrow.pose(at: 0, reduceMotion: true)
        #expect(arrow.root.opacity < 0.01)
        for case .slide(let part, _, _) in arrow.parts {
            #expect(CATransform3DIsIdentity(part.transform))
        }
        arrow.pose(at: 1, reduceMotion: true)
        #expect(arrow.root.opacity > 0.99)
        #expect(arrow.root.sublayers?.filter { $0.shadowOpacity > 0 }.count == 1)
    }

    @Test("A password beyond initial target clearance still blocks a beam")
    func beyondTarget() throws {
        let field = CGRect(x: 307, y: 260, width: 60, height: 25)
        let placement = Placement(window: screen, secrets: [field])
        guard case .draw(let point) = placement.place(MorseOverlay.Mark(.point), on: target) else {
            Issue.record("target should be clear")
            return
        }
        let plan = try #require(CursorPlan.choose(for: target, in: screen, avoiding: point.avoid, intent: .indicate))
        #expect(!field.insetBy(dx: -Placement.keepAway, dy: -Placement.keepAway).contains(plan.hand))
        #expect(plan.out != CGVector(dx: 1, dy: 0))
    }
}
