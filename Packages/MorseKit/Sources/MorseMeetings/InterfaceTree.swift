import Foundation

/// One element of a window, as Accessibility describes it.
struct InterfaceNode: Sendable {
    /// Its place in the tree, given by `add`.
    fileprivate(set) var index = 0
    var parent: Int?
    var role = ""
    var title = ""
    var detail = ""
    var value = ""
    var identifier = ""
    var url: URL?
    var frame: CGRect?

    var labels: [String] { [title, detail, value].filter { !$0.isEmpty } }
}

/// A window read once, held in memory: nothing here is logged or saved. A parent always comes
/// before its children.
struct InterfaceTree: Sendable {
    private(set) var nodes: [InterfaceNode] = []
    private var kids: [[Int]] = []

    @discardableResult
    mutating func add(_ node: InterfaceNode) -> Int {
        let index = nodes.count
        var node = node
        node.index = index
        nodes.append(node)
        kids.append([])
        if let parent = node.parent { kids[parent].append(index) }
        return index
    }

    func children(of node: InterfaceNode) -> [InterfaceNode] {
        kids[node.index].map { nodes[$0] }
    }

    /// Everything below `node`, top down.
    func inside(_ node: InterfaceNode) -> [InterfaceNode] {
        var found: [InterfaceNode] = []
        var queue = kids[node.index][...]
        while let next = queue.popFirst() {
            found.append(nodes[next])
            queue += kids[next]
        }
        return found
    }

    func page(where matches: (URL) -> Bool) -> InterfaceNode? {
        nodes.first { $0.role == "AXWebArea" && $0.url.map(matches) == true }
    }
}
