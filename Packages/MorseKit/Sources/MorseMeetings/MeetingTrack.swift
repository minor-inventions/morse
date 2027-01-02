import AVFoundation
import MorseAudio
import MorseCore
import os

/// One side of a call, written to disk as it's heard: 16 kHz mono, two bytes a sample. A sample's
/// place in the file is its time, so quiet stretches when nothing arrives stay in step.
final class MeetingTrack: @unchecked Sendable {
    // @unchecked: `source` is touched only by `open` and `close`, which MeetingRecording calls one at
    // a time; what the source's thread writes is in `state`, behind its lock.
    private struct State: @unchecked Sendable {
        // @unchecked: FileHandle and AVAudioPCMBuffer aren't Sendable; used only under the lock.
        var file: FileHandle?
        var resampler: Resampler?
        var early: [(AVAudioPCMBuffer, UInt64)] = []
        /// Samples written.
        var end = 0
        var heardAt: UInt64 = 0
        var heardSound = false
        /// Host time something louder than a quiet room last came.
        var loudAt: UInt64
        var failed = false
    }

    private let makeSource: () -> any AudioSource
    private var source: (any AudioSource)?
    private let state: OSAllocatedUnfairLock<State>
    private let start: UInt64
    private let leavingOut: OwnSpeech?
    /// Host clock drift and jitter below this isn't a gap.
    private static let gap = 0.2

    /// What was said during the takes in `leavingOut` is written as silence: it never reaches the disk.
    init(
        to url: URL, from start: UInt64, leavingOut: OwnSpeech? = nil, source: @escaping () -> any AudioSource
    ) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
        else { throw CocoaError(.fileWriteUnknown) }
        let file = try FileHandle(forWritingTo: url)
        self.start = start
        self.leavingOut = leavingOut
        makeSource = source
        state = OSAllocatedUnfairLock(uncheckedState: State(file: file, loudAt: start))
    }

    /// Opens the source, or a fresh one after a device changed.
    func open() throws {
        source?.stop()
        state.withLock { $0.resampler = nil }
        let source = makeSource()
        let format = try source.start { [state, start, leavingOut] chunk, end in
            nonisolated(unsafe) let chunk = chunk
            state.withLock { Self.receive(chunk, end: end, start: start, leavingOut: leavingOut, into: &$0) }
        }
        guard let resampler = Resampler(from: format) else {
            source.stop()
            throw RecorderError.unsupportedFormat
        }
        self.source = source
        state.withLock { [start, leavingOut] state in
            state.resampler = resampler
            state.heardAt = mach_absolute_time()
            let early = state.early
            state.early = []
            for (chunk, end) in early {
                Self.receive(chunk, end: end, start: start, leavingOut: leavingOut, into: &state)
            }
        }
    }

    private static func receive(
        _ chunk: AVAudioPCMBuffer, end: UInt64, start: UInt64, leavingOut: OwnSpeech?, into state: inout State
    ) {
        guard let resampler = state.resampler else { return state.early.append((chunk, end)) }
        state.heardAt = end
        var samples = resampler.convert(chunk)
        guard let file = state.file, !samples.isEmpty, end > start else { return }
        let due = Int(AVAudioTime.seconds(forHostTime: end - start) * Double(Audio.sampleRate)) - samples.count
        if Double(due - state.end) > gap * Double(Audio.sampleRate) { state.end = due }
        if !state.heardSound { state.heardSound = samples.contains { $0 != 0 } }
        // Talking to Morse still shows someone is there, so it doesn't end a quiet recording.
        if Audio.loudness(samples) >= Utterances.speech { state.loudAt = end }
        leavingOut?.silence(&samples, endingAt: end)
        let data = samples.map { Int16(max(-1, min(1, $0)) * 32_767) }.withUnsafeBytes { Data($0) }
        do {
            try file.seek(toOffset: UInt64(state.end * 2))
            try file.write(contentsOf: data)
            state.end += samples.count
        } catch {
            state.failed = true
        }
    }

    /// Whether anything but silence came. A tap macOS hasn't allowed gives exact zeros.
    var heardSound: Bool { state.withLock { $0.heardSound } }
    var failed: Bool { state.withLock { $0.failed } }

    /// How long since anyone spoke or anything played.
    var quietFor: Double { Self.since(state.withLock { $0.loudAt }) }

    /// How long since the source last handed anything over.
    var silentFor: Double { Self.since(state.withLock { $0.heardAt }) }

    private static func since(_ last: UInt64) -> Double {
        let now = mach_absolute_time()
        return now > last ? AVAudioTime.seconds(forHostTime: now - last) : 0
    }

    func close() {
        source?.stop()
        source = nil
        state.withLock {
            try? $0.file?.close()
            $0.file = nil
        }
    }
}

protocol MeetingCapture: Sendable {
    var seconds: Double { get }
    var heardCall: Bool { get }
    var quietFor: Double { get }
    var failed: Bool { get }
    func stop()
}

/// Both sides of a call being recorded.
final class MeetingRecording: MeetingCapture, @unchecked Sendable {
    // @unchecked: `output` and `timer` are touched only on `queue`.
    let started: UInt64
    private let mic: MeetingTrack
    private let call: MeetingTrack
    private let queue = DispatchQueue(label: "fyi.savi.morse.meeting", qos: .userInitiated)
    private var timer: DispatchSourceTimer?
    private var output: String?

    init(folder: MeetingFolder) throws {
        started = mach_absolute_time()
        mic = try MeetingTrack(to: folder.mic, from: started, leavingOut: .shared) { Microphone() }
        call = try MeetingTrack(to: folder.call, from: started) { SystemAudio() }
        do {
            try mic.open()
            // Read before opening, so a change meanwhile is caught by `check`.
            output = SystemAudio.output
            try call.open()
        } catch {
            mic.close()
            call.close()
            throw error
        }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in self?.check() }
        timer.resume()
        self.timer = timer
    }

    var seconds: Double { AVAudioTime.seconds(forHostTime: mach_absolute_time() - started) }
    var heardCall: Bool { call.heardSound }
    /// Both sides quiet, for this many seconds.
    var quietFor: Double { min(mic.quietFor, call.quietFor) }
    /// The disk is full, or the folder is gone.
    var failed: Bool { mic.failed || call.failed }

    /// Headphones coming or going stop the mic's engine and leave the tap on the old output or rate.
    private func check() {
        if mic.silentFor > 3 { try? mic.open() }
        let now = SystemAudio.output
        if now != output, now != nil, (try? call.open()) != nil { output = now }
    }

    func stop() {
        queue.sync {
            timer?.cancel()
            timer = nil
        }
        mic.close()
        call.close()
    }
}
