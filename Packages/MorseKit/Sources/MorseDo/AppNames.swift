import MorseModels

/// The names of the apps on this Mac, for a model that has to work out which one a misheard word meant.
public enum AppNames {
    static let most = 60

    /// None for a provider that gets only the request itself.
    public static func sent(_ names: [String], to planner: any Planner) -> [String] {
        planner.task("", withHistory: "names").isEmpty ? [] : names
    }

    /// What a request says about the apps here, or "" when there are none to name.
    public static func note(_ names: [String]) -> String {
        // An app picks its own name, so a sentence for a name is left out.
        let names = names.filter { $0.count <= 40 }
        guard !names.isEmpty else { return "" }
        // In a fixed order, so the request starts the same way from one task to the next and
        // the provider's prompt cache covers it.
        let listed = names.prefix(most).sorted { ($0.lowercased(), $0) < ($1.lowercased(), $1) }
        return """
            Apps on this Mac besides Apple's own: \(listed.joined(separator: ", ")). Speech recognition \
            can write an app's name as other words that sound like it. If the request makes sense only with one of \
            these apps, that is what the user said. A word that makes sense as it stands is not an app.
            """
    }
}
