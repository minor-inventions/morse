import Foundation
import MorseDo

/// Only reviewed destinations can cross the persistence boundary. The query
/// belongs to one invocation and is never part of the saved definition.
@MainActor struct WorkflowArchive {
    struct Recipe: Codable, Equatable, Sendable {
        let apps: [String]
        let search: String?

        init(_ workflow: Workflow) {
            apps = workflow.apps
            search = workflow.site
        }

        var workflow: Workflow? { Workflow(apps: apps, site: search) }
        var valid: Bool { workflow != nil }
    }

    struct Versions: Codable, Equatable, Sendable {
        let current: Recipe
        let previous: Recipe?
    }

    private struct File: Codable {
        let version: Int
        var entries: [String: Versions]
    }

    enum Problem: Error { case invalid, unavailable, changed }
    let url: URL

    func read() throws -> [String: Versions] {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return [:]
        }
        let file = try JSONDecoder().decode(File.self, from: data)
        guard file.version == 1, file.entries.count <= 32,
            file.entries.allSatisfy({ name, versions in
                Self.valid(name) && versions.current.valid && versions.previous?.valid != false
            })
        else { throw Problem.invalid }
        return file.entries
    }

    /// Bind the review to the exact version shown to the user. An identical
    /// save must not displace the last distinct version.
    func remember(_ recipe: Recipe, named name: String, replacing reviewed: Versions?) throws {
        guard Self.valid(name), recipe.valid else { throw Problem.invalid }
        var entries = try read()
        guard entries[name] == reviewed else { throw Problem.changed }
        guard reviewed?.current != recipe else { return }
        guard reviewed != nil || entries.count < 32 else { throw Problem.unavailable }
        entries[name] = Versions(current: recipe, previous: reviewed?.current)
        try write(entries)
    }

    func restore(_ name: String, reviewed: Versions) throws {
        guard let previous = reviewed.previous else { throw Problem.unavailable }
        try remember(previous, named: name, replacing: reviewed)
    }

    func forget(_ name: String, reviewed: Versions) throws {
        var entries = try read()
        guard entries[name] == reviewed else { throw Problem.changed }
        entries[name] = nil
        try write(entries)
    }

    func clear() throws { try PrivateFile.remove(url) }

    private func write(_ entries: [String: Versions]) throws {
        if entries.isEmpty { return try clear() }
        try PrivateFile.write(JSONEncoder().encode(File(version: 1, entries: entries)), to: url)
    }

    private static func valid(_ name: String) -> Bool {
        name.wholeMatch(of: /[a-z][a-z0-9-]{0,31}/) != nil
    }
}
