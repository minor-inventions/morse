import Testing

@testable import MorseMeetings

/// Which requests to the assistant are about meeting notes.
struct MeetingOrderTests {
    @Test(arguments: [
        "Take notes on this meeting.", "take notes", "Start taking notes", "Please take meeting notes now",
        "Can you take notes for this call?", "Hey Morse, take notes on this Zoom call", "Record this meeting",
        "transcribe this call", "Start meeting notes",
    ]) func starts(request: String) { #expect(MeetingOrder(request, recording: false) == .start) }

    @Test(arguments: ["Stop taking notes.", "stop notes", "End the meeting notes", "Please stop taking meeting notes"])
    func stops(request: String) { #expect(MeetingOrder(request, recording: false) == .stop) }

    @Test func stopRecordingIsMorsesOnlyWhileItRecords() {
        #expect(MeetingOrder("Stop recording", recording: true) == .stop)
        #expect(MeetingOrder("Stop recording", recording: false) == nil)
    }

    @Test(arguments: [
        "Take notes on this PDF", "Take meeting notes and email them to Sam", "Take a note to call Mum",
        "Open Notes", "Record a video", "What are the notes from this meeting?", "Don't take notes",
        "Stop the music", "Take notes in the Notes app",
    ]) func leavesOtherRequestsAlone(request: String) { #expect(MeetingOrder(request, recording: true) == nil) }
}
