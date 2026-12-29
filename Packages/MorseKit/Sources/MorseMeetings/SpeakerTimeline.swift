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
    var muteChanges: [Double] {
        let known = looks.filter { $0.muted != nil }
        return zip(known, known.dropFirst()).filter { $0.muted != $1.muted }.map { ($0.time + $1.time) / 2 }
    }

    /// Whether the call couldn't hear the user between `start` and `end`. False when it isn't clear.
    func muted(from start: Double, to end: Double) -> Bool {
        let known = looks.filter { $0.muted != nil }
        var near = known.filter { $0.time >= start && $0.time <= end }
        // A word or two can fall between looks.
        if near.isEmpty {
            func distance(_ look: Look) -> Double { max(start - look.time, look.time - end) }
            near = known.min { distance($0) < distance($1) }.map { distance($0) <= 3 ? [$0] : [] } ?? []
        }
        return near.count { $0.muted == true } * 2 > near.count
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
