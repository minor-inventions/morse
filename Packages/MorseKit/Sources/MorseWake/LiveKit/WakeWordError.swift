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

/// Errors raised by ``WakeWordModel`` and ``WakeWordListener``.
enum WakeWordError: Error, LocalizedError, Sendable {
    /// No model file at the given URL.
    case classifierNotFound(url: URL)
    /// The file is not a streaming wake word model (v1 classifiers are not supported).
    case notStreamingModel(url: URL)
    /// The model did not return an expected output.
    case modelOutputMissing(key: String)
    /// ONNX Runtime failed.
    case runtimeFailure(underlying: Error)

    public var errorDescription: String? {
        switch self {
        case .classifierNotFound(let url):
            return "LiveKitWakeWord: model not found at \(url.path)."
        case .notStreamingModel(let url):
            return "LiveKitWakeWord: \(url.lastPathComponent) is not a streaming wake word model "
                + "(v1 classifier models are not supported; retrain with livekit-wakeword train)."
        case .modelOutputMissing(let key):
            return "LiveKitWakeWord: model output '\(key)' missing."
        case .runtimeFailure(let underlying):
            return "LiveKitWakeWord: ONNX Runtime error (\(underlying))."
        }
    }
}
