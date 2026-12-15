import Foundation
import MorseCore
import Testing

@Suite struct TraceTests {
    @Test("Spans in order, gaps between them, total once finished")
    func summary() {
        let began = ContinuousClock.now
        let trace = Trace(at: began)
        _ = trace.measure("stop") { usleep(20_000) }
        usleep(10_000)
        let value = trace.measure("transcribe") { () -> Int in
            usleep(30_000)
            return 42
        }
        #expect(value == 42)
        #expect(trace.total == nil)
        #expect(trace.summary.hasPrefix("release→paste unfinished"))
        trace.finish()

        let spans = trace.spans
        #expect(spans.map(\.name) == ["stop", "transcribe"])
        #expect(spans[0].length >= .milliseconds(20))
        #expect(spans[1].start >= spans[0].start + spans[0].length + .milliseconds(10))
        let total = try! #require(trace.total)
        #expect(total >= .milliseconds(60))

        let line = trace.summary
        #expect(line.hasPrefix("release→paste \(total.milliseconds) ms | stop "))
        #expect(line.contains(", gap "))
        #expect(line.contains(", transcribe "))
    }

    @Test("Work timed across threads counts from when it started")
    func spanFromAnotherThread() async {
        let trace = Trace()
        let started = ContinuousClock.now
        // timing-ok: a sleep never ends early, so the span is at least this long
        try? await Task.sleep(for: .milliseconds(15))
        trace.add("to main", from: started)
        #expect(trace.spans.first?.length ?? .zero >= .milliseconds(15))
    }

    @Test("Finishing twice keeps the first time: the paste, not what follows")
    func finishOnce() {
        let trace = Trace()
        trace.finish()
        let first = trace.total
        usleep(5_000)
        trace.finish()
        #expect(trace.total == first)
    }
}
