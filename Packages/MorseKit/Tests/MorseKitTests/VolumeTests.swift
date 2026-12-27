import Synchronization
import Testing

@testable import MorseDo

@Suite struct VolumeTests {
    private final class Output: SoundOutput {
        let state: Mutex<(level: Int?, muted: Bool)>
        init(_ level: Int?, muted: Bool = false) { state = Mutex((level, muted)) }
        var level: Int? { state.withLock { $0.level } }
        var muted: Bool? { state.withLock { $0.level == nil ? nil : $0.muted } }
        func set(level: Int) -> Bool {
            state.withLock {
                guard $0.level != nil else { return false }
                $0.level = level
                return true
            }
        }
        func set(muted: Bool) -> Bool {
            state.withLock {
                $0.muted = muted
                return $0.level != nil
            }
        }
    }

    private func run(_ line: String, on output: Output) throws -> String {
        guard case .volume(let step) = try AgentCommand.parse(line) else { throw LineError("not volume") }
        return try step.perform(on: output)
    }

    @Test(
        "It turns the sound up, down or to a level, within 0 to 100",
        arguments: [
            ("volume down", 50, 40), ("volume up 25", 50, 75), ("volume up", 95, 100), ("volume down 30", 20, 0),
            ("volume 30", 80, 30), ("volume 30%", 80, 30), ("volume 0", 80, 0),
        ])
    func level(_ line: String, from: Int, to: Int) throws {
        let output = Output(from)
        #expect(try run(line, on: output) == "set the volume from \(from) to \(to) of 100")
        #expect(output.level == to)
    }

    @Test("Mute and unmute leave the level; turning it up is heard, turning it down stays silent")
    func mute() throws {
        let output = Output(50)
        _ = try run("volume mute", on: output)
        #expect(output.muted == true && output.level == 50)
        _ = try run("volume down", on: output)
        #expect(output.muted == true)
        _ = try run("volume up", on: output)
        #expect(output.muted == false)
        _ = try run("volume mute", on: output)
        _ = try run("volume unmute", on: output)
        #expect(output.muted == false && output.level == 50)
    }

    @Test("An output with no volume says so")
    func fixed() {
        for line in ["volume down", "volume 20", "volume mute"] {
            #expect(throws: StepRefusal.self) { try run(line, on: Output(nil)) }
        }
    }

    @Test(
        "Anything else isn't a volume",
        arguments: ["volume", "volume loud", "volume 101", "volume -5", "volume up x"])
    func unreadable(_ line: String) {
        #expect(throws: LineError.self) { try AgentCommand.parse(line) }
    }
}
