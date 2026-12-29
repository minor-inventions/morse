#if DEBUG
    import Foundation

    extension Meetings {
        /// A made-up meeting, for snapshots.
        public static func sample(
            _ title: String, platform: String, people: [Person], transcript: [Said], notes: String?,
            asides: [Said]? = nil, missedCall: Bool = false
        ) -> Meeting {
            var meeting = Meeting(platform: .named(platform), started: .now.addingTimeInterval(-7_200))
            meeting.title = title
            meeting.seconds = 1_860
            meeting.stage = .done
            meeting.people = people
            meeting.transcript = transcript
            meeting.notes = notes
            meeting.asides = asides
            meeting.missedCall = missedCall
            return meeting
        }
    }
#endif
