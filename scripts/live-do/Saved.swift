import Foundation

/// Morse's saved preferences, read to label the results.
struct Saved {
    let bundle: String

    init(_ bundle: String) { self.bundle = bundle }

    /// The value, or nil when it isn't set.
    subscript(key: String) -> String? {
        let value = shell("/usr/bin/defaults", ["read", bundle, key]).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty || value.contains("does not exist") ? nil : value
    }

    /// Arguments that set the assistant model's thinking effort for one launch: the same
    /// `assistantThinkingEfforts` entry Settings writes, for the model picked there.
    func effortArguments(_ level: String) -> [String]? {
        guard let cloud = self["assistantCloud"] else { return nil }
        let slot = cloud == "chatGPT" ? self["assistantChatGPTID"].map { "chatGPT.\($0)" } : cloud
        guard let slot, let models = self["assistantModels"] else { return nil }
        // `defaults read` prints the dictionary as `"slot" = "model";` lines.
        let model = models.split(separator: "\n").lazy.compactMap { line -> String? in
            let parts = line.split(separator: "=", maxSplits: 1).map {
                $0.trimmingCharacters(in: CharacterSet(charactersIn: " \";"))
            }
            return parts.count == 2 && parts[0] == slot ? parts[1] : nil
        }.first
        guard let model else { return nil }
        return ["-assistantThinkingEfforts", "{\"\(slot)/\(model)\" = \"\(level)\";}"]
    }
}
