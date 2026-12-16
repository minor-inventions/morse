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
                throw OptionError("--provider is openai, anthropic or chatgpt, with :model after it if you like.")
            }
            let model = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : nil
            if model == "" { throw OptionError("Name the model after the colon: --provider \(kind.rawValue):<model>.") }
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

    /// Flags as written after the program's name: `--flag value` or `--flag=value`.
    public init(arguments: [String]) throws(OptionError) {
        var values: [String: String] = [:]
        var seen: Set<String> = []
        var rest = arguments[...]
        while let argument = rest.popFirst() {
            let split = argument.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let flag = String(split[0])
            guard flag.hasPrefix("--"), Self.switches.contains(flag) || Self.valued.contains(flag) else {
                throw OptionError(
                    flag.hasPrefix("-")
                        ? "There's no \(flag) option." : "Unexpected \"\(argument)\": put the task in --text.")
            }
            guard seen.insert(flag).inserted else { throw OptionError("\(flag) is given twice.") }
            if Self.switches.contains(flag) {
                guard split.count == 1 else { throw OptionError("\(flag) takes no value.") }
                continue
            }
            let value: String
            if split.count > 1 {
                value = String(split[1])
            } else if let next = rest.first, !Self.valued.contains(next), !Self.switches.contains(next) {
                value = next
                rest = rest.dropFirst()
            } else {
                throw OptionError("\(flag) needs a value.")
            }
            guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw OptionError("\(flag) needs a value.")
            }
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
        log = values["--log"]
        if noLog, log != nil { throw OptionError("--log and --no-log don't go together.") }
        if let written = values["--turns"] {
            guard let turns = Int(written), (1...Self.mostTurns).contains(turns) else {
                throw OptionError("--turns is a number from 1 to \(Self.mostTurns).")
            }
            self.turns = turns
        }
    }
}
