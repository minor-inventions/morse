// cat scripts/live-test/OpenedField.swift scripts/test-opened-field/main.swift | swift -
import Foundation

struct Node {
    let role: String
    var url: URL? = nil
    var children: [Node] = []
}

let file = URL(fileURLWithPath: "/fixtures/test.html")
let other = URL(fileURLWithPath: "/other/test.html")
let address = Node(role: "AXTextField")
let draft = Node(role: "AXTextArea")
func selected(_ page: Node, document: URL? = nil, requested: URL = file) -> String? {
    let window = Node(role: "AXWindow", url: document, children: [address, page])
    return openedField(in: window, file: requested, role: { $0.role }, location: { $0.url }, children: { $0.children })?.role
}

precondition(selected(address) == nil)
precondition(selected(draft, document: other) == nil)
precondition(selected(draft, document: file) == nil)
let note = URL(fileURLWithPath: "/fixtures/note.txt")
precondition(selected(draft, document: note, requested: note) == "AXTextArea")
precondition(selected(Node(role: "AXWebArea", url: file)) == nil)
precondition(selected(Node(role: "AXWebArea", children: [draft]), document: file) == nil)
precondition(selected(Node(role: "AXWebArea", url: other, children: [draft]), document: file) == nil)
precondition(selected(Node(role: "AXWebArea", url: file, children: [draft])) == "AXTextArea")
precondition(selected(Node(role: "AXWebArea", url: file, children: [address])) == "AXTextField")
