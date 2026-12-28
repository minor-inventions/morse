import Foundation

/// A browser window can already name the new file while still showing the old page.
/// Only trust the web area's own URL. For native documents use the window's AXDocument.
func openedField<Node>(
    in window: Node, file: URL, role: (Node) -> String?, location: (Node) -> URL?, children: (Node) -> [Node]
) -> Node? {
    func matches(_ node: Node) -> Bool {
        guard let url = location(node), url.isFileURL, (url.host ?? "").isEmpty || url.host == "localhost" else {
            return false
        }
        return url.standardizedFileURL.path.utf8.elementsEqual(file.standardizedFileURL.path.utf8)
    }

    var hasWebArea = false
    var native: [Node] = []
    func find(_ node: Node, inPage: Bool, depth: Int) -> Node? {
        guard depth < 30, let kind = role(node) else { return nil }
        let web = kind == "AXWebArea"
        if web {
            hasWebArea = true
            guard !inPage, matches(node) else { return nil }
        }
        if inPage && (kind == "AXTextField" || kind == "AXTextArea") { return node }
        if !inPage && kind == "AXTextArea" { native.append(node) }
        for child in children(node) {
            if let field = find(child, inPage: inPage || web, depth: depth + 1) { return field }
        }
        return nil
    }
    if let field = find(window, inPage: false, depth: 0) { return field }
    guard !hasWebArea, !["html", "htm", "xhtml"].contains(file.pathExtension.lowercased()),
        native.count == 1, matches(window)
    else { return nil }
    return native.first
}

func requiredOpenPath(_ argument: String?) -> String {
    guard let path = argument, !path.isEmpty, !path.hasPrefix("--") else {
        print("--open requires a file.")
        exit(1)
    }
    return URL(fileURLWithPath: path).path
}
