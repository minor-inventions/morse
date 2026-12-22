import Foundation

public enum VisualError: Error { case invalid, limit, incomplete }

/// Only a completed stream or a checked archive can produce a flow.
public struct Flow: Codable, Equatable, Sendable {
    public struct Node: Codable, Equatable, Sendable {
        public enum State: String, Codable, Sendable { case normal, offline, emphasized }
        public let id: String
        public let label: String
        public let state: State
    }
    public struct Edge: Codable, Hashable, Sendable {
        public let from: String
        public let to: String
    }
    public let version: Int
    public let scene: Scene?
    public let revision: UUID
    public let title: String
    public let summary: String
    public let nodes: [Node]
    public let edges: [Edge]

    public static func generated(
        title: String, summary: String, control: String, source: String, preview: Data, stages: [String] = [],
        extraControls: [String] = [], simulation: Simulation? = nil
    ) throws
        -> Flow
    {
        guard !source.isEmpty, source.utf8.count <= 24576 else { throw VisualError.limit }
        var scene = Scene(
            preview: preview, parts: nil, document: nil, kind: .generated, title: title, summary: summary,
            labels: stages.isEmpty ? nil : stages, values: nil, marks: nil, control: control)
        guard extraControls.count <= 2, extraControls.allSatisfy({ valid($0) && $0.count <= 32 }) else {
            throw VisualError.limit
        }
        scene.extraControls = extraControls
        scene.program = source
        scene.simulation = simulation
        return try Flow(title: title, summary: summary, nodes: [], edges: [], scene: scene)
    }

    init(title: String, summary: String, nodes: [Node], edges: [Edge], scene: Scene? = nil) throws {
        self.scene = scene
        version = 1
        revision = UUID()
        self.title = title
        self.summary = summary
        self.nodes = nodes
        self.edges = edges
        try validate()
    }

    private enum CodingKeys: CodingKey { case scene, version, revision, title, summary, nodes, edges }
    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        scene = try box.decodeIfPresent(Scene.self, forKey: .scene)
        version = try box.decode(Int.self, forKey: .version)
        revision = try box.decode(UUID.self, forKey: .revision)
        title = try box.decode(String.self, forKey: .title)
        summary = try box.decode(String.self, forKey: .summary)
        nodes = try box.decode([Node].self, forKey: .nodes)
        edges = try box.decode([Edge].self, forKey: .edges)
        try validate()
    }

    static func valid(_ text: String) -> Bool {
        text.count <= 160 && !text.allSatisfy(\.isWhitespace)
            && !text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
    }

    private func validate() throws {
        if let scene {
            guard version == 1, nodes.isEmpty, edges.isEmpty, scene.title == title, scene.summary == summary else {
                throw VisualError.invalid
            }
            return try scene.validate()
        }
        let ids = Set(nodes.map(\.id))
        guard version == 1, Self.valid(title), Self.valid(summary), (1...32).contains(nodes.count),
            ids.count == nodes.count, edges.count <= 64, Set(edges).count == edges.count,
            nodes.allSatisfy({ Self.valid($0.label) && Self.valid($0.id) && $0.id.utf8.count <= 48 }),
            edges.allSatisfy({ ids.contains($0.from) && ids.contains($0.to) })
        else { throw VisualError.invalid }
    }
}

/// Records are buffered as bytes so that a split CRLF or Unicode scalar is harmless.
/// Edits touch private copies until both the end marker and transport EOF arrive.
public struct FlowStream: Sendable {
    private var scene: Scene?
    private var line = Data()
    private var total = 0
    private var nesting = 0
    private var quoted = false
    private var escaped = false
    private var operations = 0
    private var ended = false
    private var title = ""
    public private(set) var summary: String?
    /// Display only. Never use a partial scene for history, validation or fallback.
    public private(set) var scenePreview: String?

    private mutating func previewHeader() {
        guard scenePreview == nil, line.count <= 1024,
            let header = try? JSONDecoder().decode([String: String].self, from: line + Data([125])),
            header.count == 3, let kind = header["kind"].flatMap(Scene.Kind.init(rawValue:)), kind != .generated,
            let title = header["title"], Flow.valid(title),
            let text = header["summary"], Flow.valid(text)
        else { return }
        scenePreview = text
    }

    private var nodes: [Flow.Node]
    private var edges: [Flow.Edge]
    private let editing: Bool
    private var touched = Set<String>()

    public init(base: Flow? = nil) {
        nodes = base?.nodes ?? []
        edges = base?.edges ?? []
        editing = base != nil
    }

    public mutating func append(_ bytes: Data) throws {
        guard bytes.count <= 65536 - total else { throw VisualError.limit }
        total += bytes.count
        for byte in bytes {
            if byte == 10 && nesting == 0 {
                try consume()
            } else {
                if summary == nil {
                    if !quoted, nesting == 1, byte == 44 || byte == 125 { previewHeader() }
                    if escaped {
                        escaped = false
                    } else if quoted && byte == 92 {
                        escaped = true
                    } else if byte == 34 {
                        quoted.toggle()
                    } else if !quoted && byte == 123 {
                        nesting += 1
                    } else if !quoted && byte == 125 {
                        nesting -= 1
                    }
                }
                guard line.count < 8192 || (summary == nil && line.first == 123) else { throw VisualError.limit }
                line.append(byte)
            }
        }
    }

    public mutating func finish() throws -> Flow {
        try consume()
        if let scene { return try Flow(title: scene.title, summary: scene.summary, nodes: [], edges: [], scene: scene) }
        guard ended, let summary, operations > 0 else { throw VisualError.incomplete }
        return try Flow(title: title, summary: summary, nodes: nodes, edges: edges)
    }

    private mutating func consume() throws {
        defer { line.removeAll(keepingCapacity: true) }
        if line.allSatisfy({ [9, 13, 32].contains($0) }) { return }
        if !ended, summary == nil, let value = try? JSONDecoder().decode(Scene.self, from: line) {
            guard value.kind != .generated else { throw VisualError.invalid }
            try value.validate()
            scene = value
            summary = value.summary
            ended = true
            return
        }
        guard line.count <= 8192, !ended, let record = try? JSONDecoder().decode([String: String].self, from: line),
            let op = record["op"]
        else { throw VisualError.invalid }
        if summary == nil {
            guard op == "flow", record["version"] == "1", record.count == 4,
                let name = record["title"], Flow.valid(name),
                let text = record["summary"], Flow.valid(text)
            else { throw VisualError.invalid }
            title = name
            summary = text
            return
        }
        if op == "end", record.count == 1 { ended = true; return }
        operations += 1
        guard operations <= (editing ? 64 : 96) else { throw VisualError.limit }
        switch op {
        case "node", "update", "remove":
            guard let id = record["id"], touched.insert(id).inserted else { throw VisualError.invalid }
            let index = nodes.firstIndex { $0.id == id }
            if op == "remove" {
                guard editing, let index, record.count == 2 else { throw VisualError.invalid }
                nodes.remove(at: index)
                return
            }
            guard record.count == 4, let label = record["label"], let raw = record["state"],
                let state = Flow.Node.State(rawValue: raw)
            else { throw VisualError.invalid }
            let node = Flow.Node(id: id, label: label, state: state)
            if op == "node", index == nil {
                nodes.append(node)
            } else if editing, op == "update", let index {
                nodes[index] = node
            } else {
                throw VisualError.invalid
            }
        case "edge", "unlink":
            guard record.count == 3, let from = record["from"], let to = record["to"] else { throw VisualError.invalid }
            let edge = Flow.Edge(from: from, to: to)
            if op == "edge", !edges.contains(edge) {
                edges.append(edge)
            } else if editing, op == "unlink", let index = edges.firstIndex(of: edge) {
                edges.remove(at: index)
            } else {
                throw VisualError.invalid
            }
        default: throw VisualError.invalid
        }
    }
}
