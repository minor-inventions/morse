/// One mic and one final pipeline. Reserve each place on release, before
/// stopping the recorder asynchronously. A microphone interruption gets
/// exclusive use until its only copy has been offered to the user.
public struct TakeQueue<Job> {
    private struct Released {
        let id: Int
        let start: Route.Start
        var interrupted = false
        var job: Job?
    }
    private let overlap: Bool
    private var released: [Released] = []
    public private(set) var lastID = 0
    public private(set) var recording: Int?
    public private(set) var processing: Int?
    public var isEmpty: Bool { recording == nil && released.isEmpty }
    public var hasWaiting: Bool { released.contains { $0.id != processing } }

    public init(overlap: Bool = false) {
        self.overlap = overlap
    }

    public mutating func begin(_ start: Route.Start) -> Int? {
        guard recording == nil, released.count < 2 else { return nil }
        if let first = released.first {
            guard overlap, processing == first.id, !first.interrupted, !first.start.asks, !start.asks else {
                return nil
            }
        }
        lastID += 1
        recording = lastID
        return lastID
    }

    public mutating func release(_ id: Int, as start: Route.Start) {
        guard recording == id else { return }
        recording = nil
        released.append(Released(id: id, start: start))
    }

    public func awaitingAudio(_ id: Int) -> Bool {
        processing != id && released.contains { $0.id == id && $0.job == nil }
    }

    public mutating func supply(_ job: Job, for id: Int, interrupted: Bool = false) {
        guard processing != id, let index = released.firstIndex(where: { $0.id == id }), released[index].job == nil
        else { return }
        released[index].interrupted = interrupted
        released[index].job = job
    }

    public mutating func next() -> Job? {
        guard processing == nil, let job = released.first?.job else { return nil }
        processing = released[0].id
        released[0].job = nil
        return job
    }

    @discardableResult
    public mutating func remove(_ id: Int) -> Bool {
        if recording == id {
            recording = nil
            return true
        }
        guard let index = released.firstIndex(where: { $0.id == id }) else { return false }
        if processing == id { processing = nil }
        released.remove(at: index)
        return true
    }
}
