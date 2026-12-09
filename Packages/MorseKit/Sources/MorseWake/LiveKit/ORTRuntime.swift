// Copyright 2026 LiveKit, Inc.
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// From livekit/livekit-wakeword v2.1.4 (4254d1cd), client/swift. Modified for Morse:
// see LiveKit/README.md.

import Foundation
import OnnxRuntimeBindings

/// One process-wide ``ORTEnv``, and the session options Morse runs the model with.
enum ORTRuntime {
    private static let lock = NSLock()
    // Swift 6: only touched under `lock`.
    nonisolated(unsafe) private static var cachedEnv: ORTEnv?

    static func sharedEnv() throws -> ORTEnv {
        lock.lock()
        defer { lock.unlock() }
        if let env = cachedEnv { return env }
        let env = try wrap { try ORTEnv(loggingLevel: .warning) }
        cachedEnv = env
        return env
    }

    /// ONNX Runtime's CPU provider on one thread, which never spins while it waits. Upstream
    /// uses the defaults (a thread per core, spinning between steps): 35% of a core and about
    /// 520 mW in real time here, against about 2% and 20-27 mW on one thread (research/wake-word/stage, `live`).
    static func sessionOptions() throws -> ORTSessionOptions {
        let options = try wrap { try ORTSessionOptions() }
        // ONNX Runtime 1.27.0 on arm64 runs batch-1 convolutions through KleidiAI kernels that
        // return wrong results (CPU provider, and CoreML's CPU fallback); older versions accept
        // the entry and ignore it. Same default as the Python and Rust clients.
        try wrap { try options.addConfigEntry(withKey: "mlas.disable_kleidiai", value: "1") }
        try wrap { try options.setIntraOpNumThreads(1) }
        try wrap { try options.addConfigEntry(withKey: "session.intra_op.allow_spinning", value: "0") }
        try wrap { try options.addConfigEntry(withKey: "session.inter_op.allow_spinning", value: "0") }
        return options
    }

    static func wrap<T>(_ body: () throws -> T) throws -> T {
        do {
            return try body()
        } catch let error as WakeWordError {
            throw error
        } catch {
            throw WakeWordError.runtimeFailure(underlying: error)
        }
    }
}
