import Darwin
import Foundation

/// When this process started, from the kernel, so cold start can be timed from
/// the real launch rather than from whenever our code first ran.
public enum Launch {
    /// Milliseconds from this process starting to `now`, or nil if the kernel won't say.
    public static func milliseconds(until now: Date = Date()) -> Int? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&name, 4, &info, &size, nil, 0) == 0 else { return nil }
        let started = info.kp_proc.p_starttime
        let seconds = Double(started.tv_sec) + Double(started.tv_usec) / 1_000_000
        guard seconds > 0 else { return nil }
        return Int((now.timeIntervalSince1970 - seconds) * 1000)
    }
}
