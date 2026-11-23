extension Duration {
    /// Whole milliseconds, for status text and reports.
    public var milliseconds: Int { Int(components.seconds * 1000 + components.attoseconds / 1_000_000_000_000_000) }
}
