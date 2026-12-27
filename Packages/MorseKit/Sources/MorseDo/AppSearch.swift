import Foundation

/// Only apps discovered on this Mac can be launched by similarity. A score is never
/// interpreted as an address, a path, a key press or a command.
public struct AppSearch: Sendable {
    public typealias Scores = @Sendable (String, [String]) async throws -> [Float]
    let workspace: any Workspace
    let scores: Scores?

    private let askOnMiss: Bool

    public init(workspace: any Workspace, askOnMiss: Bool = false, scores: Scores? = nil) {
        self.workspace = workspace
        self.askOnMiss = askOnMiss
        self.scores = scores
    }

    static func isDescription(_ name: String) -> Bool {
        let words = name.split(separator: " ")
        guard (2...16).contains(words.count), name.count <= 140 else { return false }
        return [
            "app for ", "app where ", "app i use ", "app that ", "app to ", "tool for ", "thing i use ", "program for ",
            "application for ",
        ]
        .contains(where: name.hasPrefix)
            || [
                " manager", " editor", " viewer", " reader", " client", " tool", " browser", " player", " designer",
                " recorder", " tracker", " calendar", " calculator", " converter",
            ]
            .contains(where: name.hasSuffix)
    }

    enum Match: Equatable {
        case open(OpenTarget)
        case ask([String])
        case plan
    }

    func resolve(_ command: QuickCommand) async throws -> Match {
        switch command {
        case .direct(let target): return .open(target)
        case .appOnly(let name): return .open(.app(name))
        case .preferApp(let name, let website):
            if await workspace.application(named: name) != nil { return .open(.app(name)) }
            guard await workspace.matchingApps(name).isEmpty else { return .ask([]) }
            return .open(.web(website))
        case .description(let query, let name):
            guard let scores else {
                if await workspace.application(named: name) != nil { return .open(.app(name)) }
                return askOnMiss ? .ask([]) : .plan
            }
            let apps = await workspace.installedApps()
            try Task.checkCancellation()
            guard !apps.isEmpty else { return .ask([]) }
            let filenames = apps.filter { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            let exact = filenames.isEmpty ? apps.filter { $0.matches(name) } : filenames
            if exact.count > 1 { return choices(exact) }
            if let app = exact.first { return await confirmed(app) }
            let values = try? await scores(query, apps.map(\.searchText))
            try Task.checkCancellation()
            guard let values, values.count == apps.count, values.allSatisfy(\.isFinite),
                let best = values.max(), best >= 0.70
            else { return .ask([]) }
            let close = apps.indices.filter { best - values[$0] < 0.035 }
            guard close.count == 1, let index = close.first else {
                let ordered = close.sorted {
                    let a = apps[$0], b = apps[$1]
                    if a.running != b.running || a.lastUsed != b.lastUsed { return a.preferred(to: b) }
                    if values[$0] != values[$1] { return values[$0] > values[$1] }
                    return a.name < b.name
                }
                return choices(ordered.map { apps[$0] })
            }
            return await confirmed(apps[index])
        }
    }

    private func choices(_ apps: [InstalledApp]) -> Match {
        var names: [String] = []
        for app in apps where !names.contains(app.name) {
            names.append(app.name)
            if names.count == AgentCommand.mostChoices { break }
        }
        return .ask(names.count > 1 ? names : [])
    }

    // Installation or name resolution can change while the model loads.
    private func confirmed(_ match: InstalledApp) async -> Match {
        guard let url = await workspace.application(named: match.name),
            url.standardizedFileURL.path == match.url.standardizedFileURL.path
        else { return .ask([]) }
        return .open(.app(match.name))
    }
}
