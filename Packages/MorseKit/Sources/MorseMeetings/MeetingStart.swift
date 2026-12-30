extension Meetings {
    public enum Start: String, CaseIterable, Sendable {
        case manual = "Start manually"
        case ask = "Ask when a call starts"
        case automatic = "Start automatically"
    }

    /// Keep the persisted flags compatible with existing installations. Set automatic
    /// before enabling detection so a previous automatic choice cannot leak into Ask.
    public var startMode: Start {
        get { watching ? (automatic ? .automatic : .ask) : .manual }
        set {
            automatic = newValue == .automatic
            watching = newValue != .manual
        }
    }
}
