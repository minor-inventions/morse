import Foundation

/// The plan endpoint returns an ordered list specific to the signed-in workspace.
public struct PlanCatalog: Decodable {
    public struct Entry: Decodable, Sendable {
        public let slug: String
        public let displayName: String?
        let visibility: String?
    }
    let models: [Entry]

    public var visible: [Entry] {
        var seen = Set<String>()
        return models.compactMap { entry in
            guard entry.visibility == "list", !entry.slug.isEmpty, seen.insert(entry.slug).inserted else { return nil }
            return entry
        }
    }
}
