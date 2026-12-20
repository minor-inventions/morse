import AppKit
import MorseContext
import MorseCore
import MorseModels
import ScreenCaptureKit
import Synchronization
import Testing
import VideoToolbox

@testable import MorseDo

// Only the fixture this test launched can receive input, even if another window covers it.
private struct Target: WindowFinder {
    let window: CuaWindowRef
    func window(at point: CGPoint) -> CuaWindowRef? {
        MacWindows().window(at: point) == window ? window : nil
    }
    func topmost(at point: CGPoint) -> CuaWindowRef? { window(at: point) }
    func front(of pid: Int32) -> CuaWindowRef? {
        pid == window.pid && MacWindows().front(of: pid) == window ? window : nil
    }
}

// Cua's live MCP tool. Consume each view once, check receipts, never retry input.
private final class LiveWindow {
    private let wire: CuaWire
    private let window: CuaWindowRef
    private var view: Int?
    private var pixels = CGSize.zero
    private(set) var source = ""

    init(_ helper: CuaHelper, folder: URL, window: CuaWindowRef) throws {
        self.window = window
        let process = try helper.launch(folder)
        process.arguments = ["mcp", "--direct", "--pid", String(window.pid)]
        wire = CuaWire(pipe: try AgentProcess(helper: process, timeout: 10))
        do { try wire.initialize() } catch {
            wire.pipe.close()
            throw error
        }
    }

    func close() {
        _ = try? call(["stop": true])
        wire.pipe.close()
    }

    private func call(_ arguments: CuaWire.Object) throws -> CuaWire.Object {
        try wire.pipe.beginRequest(timeout: 10)
        return try wire.request("tools/call", ["name": "computer", "arguments": arguments], image: true)
    }

    func next(clicks: Int = 0, at point: CGPoint = .zero) throws -> Data {
        var arguments: CuaWire.Object = [:]
        if clicks > 0 {
            let frame = CuaFrame(bounds: window.bounds, pixels: pixels)
            let pixel = try CuaInput.pixel(point, in: frame)
            guard let view else { throw CuaFault() }
            arguments["view"] = view
            arguments["actions"] = Array(repeating: ["click": [Int(pixel.x), Int(pixel.y)]], count: clicks)
        }
        view = nil
        let reply = try call(arguments)
        guard reply["isError"] as? Bool != true, let meta = reply["_meta"] as? CuaWire.Object,
            let live = meta["ai.cua/live"] as? CuaWire.Object, live["window"] as? Int == window.id,
            live["completed"] as? Int == clicks, live["missing_receipt"] as? Bool == false,
            let blocks = reply["content"] as? [CuaWire.Object],
            let image = blocks.first(where: { $0["type"] as? String == "image" })?["data"] as? String,
            let data = Data(base64Encoded: image), let bitmap = NSBitmapImageRep(data: data)
        else { throw CuaFault() }
        pixels = CGSize(width: bitmap.pixelsWide, height: bitmap.pixelsHigh)
        source = try #require(live["source"] as? String)
        view = try #require(live["view"] as? Int)
        return data
    }
}

// Preserve Morse's input path and watch only the target. Compare glances as Settle does,
// using the latest frame instead of opening a new screen capture for every glance.
private final class Watch: NSObject, SCStreamOutput, Sendable {
    private let latest = Mutex<Data?>(nil)
    var frame: Data? { latest.withLock { $0 } }

    func start(_ target: CuaWindowRef) async throws -> SCStream {
        let available = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let window = try #require(
            available.windows.first {
                $0.windowID == target.id && $0.owningApplication?.processID == target.pid
            })
        let config = SCStreamConfiguration()
        config.width = Int(target.bounds.width)
        config.height = Int(target.bounds.height)
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        let stream = SCStream(
            filter: SCContentFilter(desktopIndependentWindow: window), configuration: config, delegate: nil)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: DispatchQueue(label: "counter"))
        try await stream.startCapture()
        return stream
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        var image: CGImage?
        guard let buffer = sample.imageBuffer,
            VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &image) == noErr,
            let image,
            let jpeg = NSBitmapImageRep(cgImage: image).representation(
                using: .jpeg, properties: [.compressionFactor: 0.7])
        else { return }
        latest.withLock { $0 = jpeg }
    }
}

@Suite(.enabled(if: ProcessInfo.processInfo.environment["MORSE_CUA_BENCH"] != nil))
struct LiveCuaTests {
    private enum Mode: String, CaseIterable { case current, native, packed }

    private struct Results {
        var samples: [String: [Int]] = [:]
        var stale: [String: Int] = [:]

        mutating func add(_ name: String, verified: Int, refreshes: Int) {
            samples[name, default: []].append(verified)
            if refreshes > 0 { stale[name, default: 0] += 1 }
        }

        func report() {
            for name in samples.keys.sorted() {
                let times = samples[name, default: []].sorted()
                let median = Double(times[(times.count - 1) / 2] + times[times.count / 2]) / 2
                print(
                    "\(name)  \(median) ms median verified, \(stale[name, default: 0])/\(times.count) stale first pictures"
                )
            }
        }
    }

    // Sample the middle of each stripe, in display or window coordinates. Never persist a frame.
    private func counter(_ image: Data, bounds: CGRect, window: CGRect) throws -> Int {
        let bitmap = try #require(NSBitmapImageRep(data: image))
        let y = Int((window.maxY - 70 - bounds.minY) * CGFloat(bitmap.pixelsHigh) / bounds.height)
        var value = 0
        for bit in 0..<10 {
            let x = Int(
                (window.minX + CGFloat(60 + bit * 40) - bounds.minX) * CGFloat(bitmap.pixelsWide) / bounds.width)
            guard x >= 0, y >= 0, x < bitmap.pixelsWide, y < bitmap.pixelsHigh,
                let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceGray)
            else { throw CuaFault() }
            if color.whiteComponent > 0.5 { value |= 1 << bit }
        }
        return value
    }

    @Test func benchmark() async throws {
        let env = ProcessInfo.processInfo.environment
        let build = URL(filePath: try #require(env["MORSE_CUA_BENCH"]))
        let runs = try #require(Int(env["MORSE_CUA_RUNS"] ?? "10"))
        try #require((1...50).contains(runs))  // Up to 936 increments, including warmups.
        let helper = CuaHelper(executable: build.appending(path: "cua/cua-driver"))
        try #require(helper.verified && AXIsProcessTrusted() && ScreenFrame.isAllowed)
        let fixture = Process()
        fixture.executableURL = build.appending(path: "CuaCounter")
        try fixture.run()
        defer { if fixture.isRunning { fixture.terminate() } }
        let pid = fixture.processIdentifier
        let deadline = ContinuousClock.now + .seconds(5)
        while MacWindows().front(of: pid) == nil {
            try #require(fixture.isRunning && ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(25))  // timing-ok: window readiness poll
        }
        let window = try #require(MacWindows().front(of: pid))
        let target = Target(window: window)
        let observer = MacObserver(target: "CuaCounter")
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        var results = Results()
        var expected = 0
        // Reverse the order halfway through to balance changes in load and warm caches.
        for (index, mode) in (Mode.allCases + Mode.allCases.reversed()).enumerated() {
            let second = index >= Mode.allCases.count
            let count = second ? runs / 2 : runs - runs / 2
            guard count > 0 else { continue }
            let input = CuaInput(helper: helper, windows: target)
            let watch = Watch()
            let live = mode == .packed ? try LiveWindow(helper, folder: folder, window: window) : nil
            defer { live?.close() }
            let stream = mode == .native ? try await watch.start(window) : nil
            do {
                var seen = try await observer.observe()
                try #require(seen.pid == pid)
                if let live { _ = try live.next() } else { await input.prepare(pid: pid) }
                let ready = ContinuousClock.now + .seconds(4)
                while mode == .native && watch.frame == nil {
                    try #require(ContinuousClock.now < ready)
                    try await Task.sleep(for: .milliseconds(20))  // timing-ok: first frame poll
                }
                for iteration in 0...count {
                    let round = second && iteration > 0 ? runs - count + iteration : iteration
                    for task in ["click", "four", "delayed"] {
                        let clicks = task == "four" ? 4 : 1
                        let point = CGPoint(
                            x: window.bounds.minX + (task == "delayed" ? 360 : 120), y: window.bounds.maxY - 207)
                        try await observer.check()
                        try #require(fixture.isRunning && target.window(at: point) != nil)
                        let before = watch.frame.flatMap(Glance.init(jpeg:))
                        let start = ContinuousClock.now
                        var dispatch = 0
                        var image: Data
                        var bounds = window.bounds
                        if let live {
                            image = try live.next(clicks: clicks, at: point)
                        } else {
                            for _ in 0..<clicks { try await input.click(at: point, button: .left, count: 1) }
                            dispatch = AgentRun.State.ms(.now - start)
                            if mode == .native {
                                await Settle.wait(from: before, clock: RealSleeper()) {
                                    watch.frame.flatMap(Glance.init(jpeg:))
                                }
                                image = try #require(watch.frame)
                                _ = AppControls.read(pid: pid)
                            } else {
                                await observer.settle(after: seen)
                                seen = try await observer.observe()
                                image = try #require(seen.frame)
                                bounds = try #require(seen.geometry?.display)
                            }
                        }
                        let first = AgentRun.State.ms(.now - start)
                        expected += clicks
                        var refreshes = 0
                        while try counter(image, bounds: bounds, window: window.bounds) != expected {
                            try #require(ContinuousClock.now - start < .seconds(5))
                            refreshes += 1
                            try await Task.sleep(for: .milliseconds(50))  // timing-ok: observe only, never resend input
                            switch mode {
                            case .packed: image = try #require(live).next()
                            case .native: image = try #require(watch.frame)
                            case .current:
                                seen = try await observer.observe()
                                image = try #require(seen.frame)
                            }
                        }
                        let verified = AgentRun.State.ms(.now - start)
                        if round > 0 {
                            let name = "\(live?.source ?? mode.rawValue) \(task)"
                            results.add(name, verified: verified, refreshes: refreshes)
                        }
                        print(
                            "CUA,\(CuaHelper.version),\(mode.rawValue),\(live?.source ?? mode.rawValue),\(round),\(task),\(first),\(verified),\(refreshes),\(dispatch)"
                        )
                    }
                }
            } catch {
                await input.stop()
                try? await stream?.stopCapture()
                throw error
            }
            await input.stop()
            try await stream?.stopCapture()
        }
        results.report()
    }
}
