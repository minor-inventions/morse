// Whether this Mac has room to run a task fairly. Several sessions share it, and one swamped with builds or
// simulators takes tens of seconds over a look that takes 150 ms, so what fails then says nothing.
import Foundation

enum Load {
    /// Waiting work per core, over the last minute, past which a run isn't counted.
    static let most = 12.0

    static var now: Double {
        var average = [0.0]
        guard getloadavg(&average, 1) == 1 else { return 0 }
        return average[0] / Double(ProcessInfo.processInfo.activeProcessorCount)
    }

    /// Waits for room, at most `minutes`: false when it never came.
    static func settles(within minutes: Int) -> Bool {
        guard now > most else { return true }
        print("This Mac is busy (\(String(format: "%.0f", now))× its cores): waiting, up to \(minutes) min.")
        for _ in 0..<minutes * 4 {
            sleep(ms: 15_000)
            if now <= most { return true }
        }
        return false
    }
}
