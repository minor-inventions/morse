import Darwin
import Foundation

/// A process, as far as finding Claude Code needs.
public struct RunningProcess: Sendable, Equatable {
    public let pid: Int32
    public let parent: Int32
    /// The kernel's short name (first 16 characters of the executable's name).
    public let name: String
    public let started: Date

    public init(pid: Int32, parent: Int32, name: String, started: Date) {
        self.pid = pid
        self.parent = parent
        self.name = name
        self.started = started
    }
}

/// The processes running on this Mac. Behind a protocol so the process-tree
/// logic can be tested without real processes.
public protocol ProcessTable: Sendable {
    func all() -> [RunningProcess]
    func executable(of pid: Int32) -> String?
    func arguments(of pid: Int32) -> [String]
    func workingDirectory(of pid: Int32) -> URL?
    /// CPU time used so far, in the kernel's units: only compared with itself.
    func cpuTime(of pid: Int32) -> UInt64?
}

extension ProcessTable {
    public func cpuTime(of pid: Int32) -> UInt64? { nil }
}

/// The real process table, read from the kernel. Needs no permission for the
/// user's own processes, and asks for none.
public struct SystemProcesses: ProcessTable {
    public init() {}

    public func all() -> [RunningProcess] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        // Room for processes started between the two calls.
        var processes = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 32)
        size = processes.count * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, 3, &processes, &size, nil, 0) == 0 else { return [] }
        return processes.prefix(size / MemoryLayout<kinfo_proc>.stride).map { info in
            let name = withUnsafeBytes(of: info.kp_proc.p_comm) {
                String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
            }
            let start = info.kp_proc.p_starttime
            return RunningProcess(
                pid: info.kp_proc.p_pid, parent: info.kp_eproc.e_ppid, name: name,
                started: Date(timeIntervalSince1970: Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000))
        }
    }

    public func executable(of pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// The command line, from KERN_PROCARGS2: argc, the executable path, then the arguments.
    public func arguments(of pid: Int32) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return [] }
        let count = buffer.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        var index = MemoryLayout<Int32>.size
        // Skip the executable path and the padding after it.
        while index < size, buffer[index] != 0 { index += 1 }
        while index < size, buffer[index] == 0 { index += 1 }
        var arguments: [String] = []
        while index < size, arguments.count < count {
            let start = index
            while index < size, buffer[index] != 0 { index += 1 }
            arguments.append(String(decoding: buffer[start..<index], as: UTF8.self))
            index += 1
        }
        return arguments
    }

    public func cpuTime(of pid: Int32) -> UInt64? {
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size else { return nil }
        return info.pti_total_user + info.pti_total_system
    }

    public func workingDirectory(of pid: Int32) -> URL? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) {
            String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
        return path.isEmpty ? nil : URL(fileURLWithPath: path, isDirectory: true)
    }
}
