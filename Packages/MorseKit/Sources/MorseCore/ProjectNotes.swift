import Foundation

/// Only text the user chose to remember. Never learned from history, screens, code,
/// provider replies or test output. The folder key never goes into a coding request.
public struct ProjectNotes: Sendable {
    public struct Notes: Sendable, Equatable {
        public var personal: String
        public var project: String

        public init(personal: String = "", project: String = "") {
            self.personal = personal
            self.project = project
        }

        /// Propagate saves to other reviews without replacing their unsaved drafts.
        public mutating func refresh(from saved: Self, to latest: Self) -> Bool {
            if personal == saved.personal { personal = latest.personal }
            if project == saved.project { project = latest.project }
            return (personal != latest.personal && saved.personal != latest.personal)
                || (project != latest.project && saved.project != latest.project)
        }

        public var text: String {
            [personal, project].filter { !$0.isEmpty }.joined(separator: "\n\n")
        }
    }

    private struct Store: Codable {
        var personal = ""
        var projects: [String: String] = [:]
    }

    public static let standard = ProjectNotes(
        url: URL.applicationSupportDirectory.appendingPathComponent("Morse/coding-notes.json"))

    private let url: URL
    public init(url: URL) { self.url = url }

    private func read() throws -> Store {
        do {
            return try JSONDecoder().decode(Store.self, from: Data(contentsOf: url))
        } catch CocoaError.fileReadNoSuchFile {
            return Store()
        }
    }

    public func load(for folder: URL) throws -> Notes {
        let stored = try read()
        let path = folder.standardizedFileURL.resolvingSymlinksInPath().path
        return Notes(personal: stored.personal, project: stored.projects[path] ?? "")
    }

    public func save(_ notes: Notes, for folder: URL) throws {
        guard notes.text.utf8.count <= 8_192 else { throw CodingError.notesTooLarge }
        var stored = try read()
        stored.personal = notes.personal
        let path = folder.standardizedFileURL.resolvingSymlinksInPath().path
        stored.projects[path] = notes.project.isEmpty ? nil : notes.project
        if stored.personal.isEmpty, stored.projects.isEmpty {
            try forgetAll()
        } else {
            try PrivateFile.write(JSONEncoder().encode(stored), to: url)
        }
    }

    public func forgetAll() throws {
        do {
            try FileManager.default.removeItem(at: url)
        } catch CocoaError.fileNoSuchFile {}
    }
}
