extension Meetings {
    /// Does what the user asked the assistant for, and says how it went.
    public func follow(_ order: MeetingOrder) async -> String {
        switch order {
        case .start:
            if recording != nil || starting { return "I’m already taking notes." }
            await record()
            if recording != nil { return "Taking notes." }
            return problem ?? "The call ended before I could take notes."
        case .stop:
            guard recording != nil else { return "I’m not taking notes right now." }
            stop()
            return "Stopped. Writing your notes."
        }
    }
}
