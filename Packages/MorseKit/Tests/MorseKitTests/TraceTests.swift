import Foundation
import MorseCore
import Testing

@testable import MorseAudio

@Suite struct TraceTests {
    @Test("Spans in order, gaps between them, total once finished")
    func summary() {
        let began = ContinuousClock.now
        let trace = Trace(at: began)
        // timing-ok: every check below is a lower bound, which a late wake can't break
        _ = trace.measure("stop") { usleep(20_000) }
        usleep(10_000)  // timing-ok: lower bounds only
        let value = trace.measure("transcribe") { () -> Int in
            usleep(30_000)  // timing-ok: lower bounds only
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
        // A busy Mac may open with a gap before "stop"; the spans come in order either way.
        #expect(line.hasPrefix("release→paste \(total.milliseconds) ms | "))
        let stop = try! #require(line.range(of: "stop \(spans[0].length.milliseconds)"))
        let transcribe = try! #require(line.range(of: "transcribe \(spans[1].length.milliseconds)"))
        #expect(stop.upperBound < transcribe.lowerBound)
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
        usleep(5_000)  // timing-ok: only says time passed; any amount passes
        trace.finish()
        #expect(trace.total == first)
    }
}
