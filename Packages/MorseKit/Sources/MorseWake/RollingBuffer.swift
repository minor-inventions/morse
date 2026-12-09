/// The last few seconds of audio, in memory only, the oldest dropped as new audio comes
/// in. Before the wake word is heard this is all Morse holds of what the mic hears.
struct RollingBuffer<Chunk> {
    struct Entry {
        let chunk: Chunk
        /// Host time (`mach_absolute_time`) just after its last frame.
        let end: UInt64
        let seconds: Double
    }

    /// How much to hold. It holds at most this plus one chunk.
    let keep: Double
    private(set) var entries: [Entry] = []
    private(set) var seconds: Double = 0

    init(keep: Double) { self.keep = keep }

    mutating func append(_ chunk: Chunk, end: UInt64, seconds: Double) {
        entries.append(Entry(chunk: chunk, end: end, seconds: seconds))
        self.seconds += seconds
        while let first = entries.first, self.seconds - first.seconds >= keep {
            entries.removeFirst()
            self.seconds -= first.seconds
        }
    }

    /// The chunks that end after `time`, oldest first.
    func since(_ time: UInt64) -> [Entry] { entries.filter { $0.end > time } }

    mutating func clear() {
        entries = []
        seconds = 0
    }
}
