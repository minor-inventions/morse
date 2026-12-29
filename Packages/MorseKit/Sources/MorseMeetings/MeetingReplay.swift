import Foundation

/// Writes up two finished tracks the way the app does, for `just meeting-eval`.
package struct MeetingReplay: Sendable {
    /// Who the meeting app showed talking at one moment.
    package struct Look: Decodable, Sendable {
        package let time: Double
        package let speaking: [String]
    }

    private let folder: MeetingFolder
    private var who = SpeakerTimeline()

    /// `folder` holds `mic.pcm` and `call.pcm`: 16 kHz mono, two bytes a sample.
    package init(folder: URL, people: [Person], looks: [Look]) {
        self.folder = MeetingFolder(url: folder)
        for look in looks { who.add(CallView(people: people), speaking: look.speaking, at: look.time) }
    }

    package func transcript(
        with transcribe: @escaping @Sendable ([Float]) async throws -> String
    ) async throws -> [Said] {
        try await MeetingWriter(transcribe: transcribe).transcript(of: folder, who: who).said
    }
}
