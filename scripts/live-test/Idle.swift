import Foundation

/// Morse sitting idle for `idleSeconds` after the runs: CPU, wakeups, energy and memory,
/// printed and returned for the JSON.
func measureIdle(seconds idleSeconds: Int) -> [String: Any]? {
    guard let before = usage() else { return nil }
    // Let the last dictation settle (clipboard restore, history write) before counting.
    sleep(ms: 3000)
    let start = usage() ?? before
    let started = Date()
    sleep(ms: idleSeconds * 1000)
    guard let end = usage() else { return nil }
    let seconds = Date().timeIntervalSince(started)
    var timebase = mach_timebase_info_data_t()
    mach_timebase_info(&timebase)
    // CPU times are in mach ticks; energy in nanojoules.
    func delta(_ a: UInt64, _ b: UInt64) -> Double { b >= a ? Double(b - a) : 0 }
    let cpuNs = (delta(start.ri_user_time, end.ri_user_time) + delta(start.ri_system_time, end.ri_system_time))
        * Double(timebase.numer) / Double(timebase.denom)
    let cpu = cpuNs / (seconds * 1e9) * 100
    // Package idle wakeups, the "Idle Wake Ups" Activity Monitor shows (a subset of interrupt wakeups).
    let wakeups = delta(start.ri_pkg_idle_wkups, end.ri_pkg_idle_wkups) / seconds
    let milliwatts = delta(start.ri_billed_energy, end.ri_billed_energy) / seconds / 1e6
    print(
        String(
            format: "Idle for %.0f s: CPU %.2f%%, %.1f wakeups/s, %.2f mW, %d MB", seconds, cpu, wakeups, milliwatts,
            megabytes(end.ri_phys_footprint)))
    return [
        "seconds": Int(seconds), "cpuPercent": cpu, "wakeupsPerSecond": wakeups, "milliwatts": milliwatts,
        "footprintMB": megabytes(end.ri_phys_footprint),
    ]
}
