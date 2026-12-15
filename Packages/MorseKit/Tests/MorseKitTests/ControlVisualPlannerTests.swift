import AppKit
import Foundation
import MorseModels
import Testing

@testable import MorseControl
@testable import MorseCore

@Suite("A visual proposal can use only the task, picture and controls the user chose")
struct ControlVisualPlannerTests {
    private let first = ControlTarget(id: 1, name: "Inbox", role: .item)
    private let second = ControlTarget(id: 2, name: "Reading", role: .item)
    private let secret = ControlTarget(id: 3, name: "Delete account", role: .button)
    private let painted = ControlTarget(id: 4, name: "Cantaloupe", role: .canvas)
    private let menu = ControlTarget(id: 5, name: "Zoom", role: .menu)
    private func scene(driver: Bool = true) -> ControlScene {
        var result = ControlScene(
            window: UUID(), pid: 44, app: "Editor", targets: [first, second, secret, painted, menu])
        result.supportsCua = driver
        return result
    }

    @Test("Label-only planning cannot share local OCR, field contents or screenshot tokens")
    func labels() async throws {
        let local = ControlPlanner(name: "Labels") { input in
            #expect(!input.contains("Cantaloupe"))
            #expect(!input.contains("Delete account"))
            #expect(input.contains("double_click"))
            #expect(!input.contains("drag"))
            return #"{"action":"right_click","target":1}"#
        }
        let choice = try await local.suggest(goal: "Find the menu", scene: scene(), previous: [])
        #expect(choice?.0 == .gesture(.rightClick, first, nil))
    }

    @Test(
        "The model has no general driver or hidden gesture",
        arguments: [
            #"{"action":"double_click","target":3}"#, #"{"action":"double_click","target":4}"#,
            #"{"action":"drag","target":1,"destination":2}"#, #"{"action":"type","text":"x","target":1}"#,
            #"{"action":"right_click","target":1,"x":2}"#, #"{"action":"arrange","layout":"hide"}"#,
            #"{"action":"choose","target":5,"text":"Buy now"}"#,
            #"{"action":"choose","target":1,"text":"Large"}"#,
        ])
    func badGesture(_ response: String) async {
        let planner = ControlPlanner(name: "Labels") { _ in response }
        await #expect(throws: ControlIssue.provider) {
            _ = try await planner.suggest(goal: "Organize my notes", scene: scene(), previous: [])
        }
    }

    @Test("Only driver-backed sessions offer app gestures")
    func capabilities() async throws {
        for (message, expected) in [
            (#"{"action":"double_click","target":1}"#, ControlStep.gesture(.doubleClick, first, nil)),
            (#"{"action":"scroll_in","target":2,"direction":"down"}"#, .gesture(.scroll(.down), second, nil)),
            (#"{"action":"choose","target":5,"text":"125%"}"#, .gesture(.choose("125%"), menu, nil)),
            (#"{"action":"arrange","layout":"left"}"#, .window(.left)),
        ] {
            let planner = ControlPlanner(name: "Assistant") { _ in message }
            let next = try await planner.suggest(goal: "Organize my notes", scene: scene(), previous: [])
            #expect(next?.0 == expected)
            await #expect(throws: ControlIssue.provider) {
                _ = try await planner.suggest(goal: "Organize my notes", scene: scene(driver: false), previous: [])
            }
        }
    }

    private func canvas() throws -> ControlScene {
        let pixels = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 1080, pixelsHigh: 540, bitsPerSample: 8, samplesPerPixel: 3,
                hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let png = try #require(pixels.representation(using: .png, properties: [:]))
        var result = scene()
        result.picture = CuaImage(
            png: png, size: .init(width: 1080, height: 540),
            frame: .init(x: -540, y: 50, width: 540, height: 270), capture: "private-capture", window: 9)
        return result
    }

    @Test("Only a shared picture can authorize a drag proposal, and both ends are validated")
    func visualSelection() async throws {
        let test = try canvas()
        struct Client: Assistant {
            let name = "Fixture"
            func answer(_ question: Question) -> AsyncThrowingStream<String, Error> {
                #expect(question.tools.isEmpty && question.history.isEmpty)
                #expect(!question.text.contains("Delete account") && !question.text.contains("private-capture"))
                #expect(question.text.contains("Cantaloupe") && question.text.contains("drag"))
                let jpeg = AssistantPrompt.picture(question)
                #expect(jpeg?.starts(with: [255, 216]) == true)
                #expect(jpeg.flatMap { Screen.size(of: $0) }?.width == 768)
                return AsyncThrowingStream { continuation in
                    continuation.yield(#"{"action":"drag","target":4,"destination":2,"more":true}"#)
                    continuation.finish()
                }
            }
        }
        let planner = ControlPlanner(name: "Assistant", assistant: Client(), picture: true)
        let answer = try await planner.suggest(goal: "Move the fruit", scene: test, previous: [])
        #expect(answer?.0 == .gesture(.drag, painted, second))
        #expect(answer?.1 == true)
        await #expect(throws: ControlIssue.picture) {
            _ = try await planner.suggest(goal: "Move the fruit", scene: scene(), previous: [])
        }
        for target in [3, 4, 200] {
            let fake = ControlPlanner(name: "Visual", picture: true) { _, _ in
                #"{"action":"drag","target":4,"destination":\#(target)}"#
            }
            await #expect(throws: ControlIssue.provider) {
                _ = try await fake.suggest(goal: "Move the fruit", scene: test, previous: [])
            }
        }
    }

    @Test("Revoking a provider before a follow-up blocks sharing")
    func revoke() async {
        let planner = ControlPlanner(name: "Off", picture: false, allowed: { false }) { _, _ in
            Issue.record("Contacted a disabled provider")
            return #"{"action":"stop"}"#
        }
        await #expect(throws: ControlIssue.changed) {
            _ = try await planner.suggest(goal: "Make it bigger", scene: scene(), previous: [])
        }
    }
}
