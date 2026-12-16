import Foundation

/// What `morse-do` was asked to do, read strictly: anything it doesn't know, a flag given
/// twice or a flag without its value is an error, never a quiet default.
public struct DoOptions: Equatable, Sendable {
    public var dryRun = false
    public var task: String
    /// Nil: pick by which key is set.
    public var provider: ProviderChoice?
    public var app: String?
    public var turns = 1
    /// Nil with `noLog` false: the default file.
    public var log: String?
    public var noLog = false

    public struct ProviderChoice: Equatable, Sendable {
        public enum Kind: String, Sendable, CaseIterable { case openai, anthropic, chatgpt }
        public var kind: Kind
        /// Nil: the provider's default; never empty.
        public var model: String?

        public init(kind: Kind, model: String? = nil) {
            self.kind = kind
            self.model = model
        }

        public init(reading written: String) throws(OptionError) {
            let parts = written.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard let kind = Kind(rawValue: parts[0].lowercased()) else {
                throw OptionError("--provider is openai[:model], anthropic[:model] or chatgpt:<model>.")
            }
            let model = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : nil
            if model == "" { throw OptionError("Name the model after the colon: --provider \(kind.rawValue):<model>.") }
            if kind == .chatgpt, model == nil {
                throw OptionError("Name the plan's model: --provider chatgpt:<model>.")
            }
            self.init(kind: kind, model: model)
        }
    }

    public struct OptionError: Error, Equatable, CustomStringConvertible {
        public var description: String
        init(_ description: String) { self.description = description }
    }

    public static let mostTurns = 20
    static let switches: Set<String> = ["--dry-run", "--no-log"]
    static let valued: Set<String> = ["--text", "--provider", "--app", "--turns", "--log"]

    public init(task: String) { self.task = task }

    /// Flags as written after the program's name, each value after its flag.
    public init(arguments: [String]) throws(OptionError) {
        var values: [String: String] = [:]
        var seen: Set<String> = []
        var rest = arguments[...]
        while let flag = rest.popFirst() {
            guard Self.switches.contains(flag) || Self.valued.contains(flag) else {
                throw OptionError(
                    flag.hasPrefix("-")
                        ? "There's no \(flag) option." : "Unexpected \"\(flag)\": put the task in --text.")
            }
            guard seen.insert(flag).inserted else { throw OptionError("\(flag) is given twice.") }
            guard Self.valued.contains(flag) else { continue }
            guard let value = rest.popFirst(), !value.hasPrefix("--"),
                !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { throw OptionError("\(flag) needs a value.") }
            values[flag] = value
        }

        guard let task = values["--text"]?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            throw OptionError("Say what to do: --text \"open gmail\".")
        }
        self.init(task: task)
        dryRun = seen.contains("--dry-run")
        noLog = seen.contains("--no-log")
        if let written = values["--provider"] { provider = try ProviderChoice(reading: written) }
        app = values["--app"]
        if let written = values["--log"] {
            // `just do` runs from Packages/MorseKit, so a relative path would land there.
            let path = NSString(string: written).expandingTildeInPath
            guard path.hasPrefix("/") else { throw OptionError("--log takes a full path, such as ~/steps.jsonl.") }
            log = path
        }
        if noLog, log != nil { throw OptionError("--log and --no-log don't go together.") }
        if let written = values["--turns"] {
            guard let turns = Int(written), (1...Self.mostTurns).contains(turns) else {
                throw OptionError("--turns is a number from 1 to \(Self.mostTurns).")
            }
            self.turns = turns
        }
    }
}
