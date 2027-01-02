import Foundation

/// Who the meeting app showed talking, over a call. Times are seconds from its start.
struct SpeakerTimeline: Codable, Equatable, Sendable {
    struct Look: Codable, Equatable, Sendable {
        let time: Double
        let names: [String]
        var muted: Bool?
    }

    private(set) var people: [Person] = []
    private(set) var looks: [Look] = []
    /// Private voice notes, started by the user or automatically on mute.
    private(set) var notes: [Note]?

    struct Note: Codable, Equatable, Sendable {
        let start: Double
        var end: Double?
        var highlight: UUID?
        /// Automatic notes also look back a little before mute was confirmed.
        var privateFrom: Double?

        func protects(_ time: Double) -> Bool {
            guard let from = privateFrom ?? (highlight == nil ? nil : start) else { return false }
            return from <= time && time < (end ?? .infinity)
        }
    }

    /// The app lights a tile a moment after the voice starts.
    private static let delay = 0.5
    /// How much of the time one name must be lit to be the speaker.
    private static let majority = 0.6

    mutating func add(_ view: CallView, speaking: [String], at time: Double) {
        for person in view.people {
            if let index = people.firstIndex(where: { $0.name == person.name }) {
                if person.isMe { people[index] = person }
            } else {
                people.append(person)
            }
        }
        let me = Set(people.filter(\.isMe).map(\.name))
        looks.append(Look(time: time, names: speaking.filter { !me.contains($0) }, muted: view.muted))
    }

    /// When the user muted or unmuted, as near as the looks on either side tell.
    private var muteChanges: [Double] {
        let known = looks.filter { $0.muted != nil }
        return zip(known, known.dropFirst()).filter { $0.muted != $1.muted }.map { ($0.time + $1.time) / 2 }
    }

    mutating func startNote(at time: Double, highlight: UUID? = nil, privateFrom: Double? = nil) {
        notes = (notes ?? []) + [Note(start: time, highlight: highlight, privateFrom: privateFrom)]
    }

    mutating func endNote(at time: Double) {
        guard let last = notes?.indices.last, notes?[last].end == nil else { return }
        notes?[last].end = time
    }

    /// Where to cut what the microphone heard, so no piece is part one thing and part another.
    var micCuts: [Double] {
        let spans = notes ?? []
        let changes = muteChanges.filter { time in !spans.contains { $0.protects(time) } }
        let boundaries = spans.flatMap { [$0.start, $0.privateFrom, $0.end].compactMap { $0 } }
        return Set(changes + boundaries).sorted()
    }

    /// Where something the user said belongs. Muted and not in a note, it's nobody's business.
    enum Place: Sendable { case call, note, nowhere }

    func place(from start: Double, to end: Double) -> Place {
        let middle = (start + end) / 2
        // A later unmute cannot move private speech into the call, even across missing readings.
        if notes?.contains(where: { $0.protects(middle) }) == true { return .note }
        if notes?.contains(where: { $0.start <= middle && middle < ($0.end ?? .infinity) }) == true {
            return muted(from: start, to: end) == false ? .call : .note
        }
        return muted(from: start, to: end) == true ? .nowhere : .call
    }

    /// Whether the call couldn't hear the user between `start` and `end`. Nil when it isn't clear.
    private func muted(from start: Double, to end: Double) -> Bool? {
        let known = looks.filter { $0.muted != nil }
        var near = known.filter { $0.time >= start && $0.time <= end }
        // A word or two can fall between looks.
        if near.isEmpty {
            func distance(_ look: Look) -> Double { max(start - look.time, look.time - end) }
            near = known.min { distance($0) < distance($1) }.map { distance($0) <= 3 ? [$0] : [] } ?? []
        }
        return near.isEmpty ? nil : near.count { $0.muted == true } * 2 > near.count
    }

    /// Who said something the Mac played between `start` and `end`. Nil when it isn't clear.
    func speaker(from start: Double, to end: Double) -> String? {
        let others = people.filter { !$0.isMe }
        // Two people, and one of them is known to be the user: no need to see who is lit.
        if others.count == 1, people.contains(where: \.isMe) { return others[0].name }
        let near = looks.filter { $0.time >= start && $0.time <= end + Self.delay }
        let lit = near.filter { $0.names.count == 1 }.map { $0.names[0] }
        guard !lit.isEmpty else { return nil }
        let counts = Dictionary(grouping: lit) { $0 }.mapValues(\.count)
        guard let top = counts.max(by: { $0.value < $1.value }),
            Double(top.value) >= Self.majority * Double(near.count { !$0.names.isEmpty })
        else { return nil }
        return top.key
    }
}
