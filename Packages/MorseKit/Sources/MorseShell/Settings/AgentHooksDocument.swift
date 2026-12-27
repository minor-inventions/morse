import CryptoKit
import Foundation

extension AgentHooks {
    /// A JSON settings file as text, with where each value starts and ends, so Morse's
    /// entries go in and come out without reformatting anything else. Adding appends after
    /// the last item with the file's own indent; removing takes out exactly that span again.
    struct Document {
        private(set) var bytes: [UInt8]

        init(_ contents: Data?) throws(Failure) {
            let bytes = [UInt8](contents ?? Data())
            self.bytes = bytes
            if bytes.allSatisfy(Parser.isSpace) {
                self.bytes = []
                return
            }
            let object: Any
            do {
                object = try JSONSerialization.jsonObject(with: Data(bytes))
            } catch {
                throw .unreadable("It isn’t valid JSON.")
            }
            guard object is [String: Any] else { throw .unreadable("It isn’t a JSON object.") }
            _ = try root()
        }

        var isEmptyObject: Bool { bytes.isEmpty || ((try? root())?.members.isEmpty ?? false) }

        /// One hook whose command calls a Morse helper, and the group it's in.
        struct Entry {
            let event: String
            let groupIndex: Int
            let hookIndex: Int
            let command: String
            let hook: [String: Any]?
            let groupKeys: Set<String>
            let hooksInGroup: Int
            let matcher: String?
        }

        func morseEntries(events: [String]) throws(Failure) -> [Entry] {
            guard !bytes.isEmpty, let hooks = try hooksObject(events: events) else { return [] }
            var found: [Entry] = []
            for member in hooks.members {
                for (g, group) in member.value.items.enumerated() {
                    guard let list = group.member("hooks"), list.kind == .array else { continue }
                    for (h, hook) in list.items.enumerated() {
                        guard let command = commandOfMorse(hook) else { continue }
                        let groupValue = json(group) as? [String: Any]
                        found.append(
                            Entry(
                                event: member.key, groupIndex: g, hookIndex: h, command: command,
                                hook: json(hook) as? [String: Any],
                                groupKeys: Set(groupValue.map { Array($0.keys) } ?? []),
                                hooksInGroup: list.items.count, matcher: groupValue?["matcher"] as? String))
                    }
                }
            }
            return found
        }

        /// Takes out every hook that calls a Morse helper, then each group, event and `hooks`
        /// left with nothing else in it.
        mutating func removeMorseEntries(events: [String]) throws(Failure) {
            while !bytes.isEmpty {
                let root = try root()
                guard let index = root.members.firstIndex(where: { $0.key == "hooks" }),
                    let hooks = try hooksObject(events: events)
                else { return }
                var next: (event: Int, group: Int, hook: Int)?
                search: for (e, member) in hooks.members.enumerated() {
                    for (g, group) in member.value.items.enumerated() {
                        guard let list = group.member("hooks"), list.kind == .array else { continue }
                        if let h = list.items.firstIndex(where: { commandOfMorse($0) != nil }) {
                            next = (e, g, h)
                            break search
                        }
                    }
                }
                guard let (e, g, h) = next else { return }
                let groups = hooks.members[e].value
                let list = groups.items[g].member("hooks")!
                if list.items.count > 1 {
                    delete(h, in: list)
                } else if groups.items.count > 1 || groups.startsInline {
                    delete(g, in: groups)
                } else if hooks.members.count > 1 || hooks.startsInline {
                    delete(e, in: hooks)
                } else {
                    delete(index, in: root)
                }
            }
        }

        /// Adds `group` to each event, creating the event and `hooks` where they're missing.
        mutating func add(group: String, events: [String]) throws(Failure) {
            if bytes.isEmpty {
                let unit = "  "
                bytes = Array(
                    ("{\n" + unit + Self.hooksMember(events, group: group, indent: unit, unit: unit) + "\n}\n").utf8)
                return
            }
            for (n, event) in events.enumerated() {
                let root = try root()
                let unit = indentUnit(root)
                guard let hooks = try hooksObject(events: events) else {
                    let rest = Array(events[n...])
                    append(to: root, unit: unit) { Self.hooksMember(rest, group: group, indent: $0, unit: unit) }
                    break
                }
                if let list = hooks.member(event) {
                    append(to: list, unit: unit) { _ in group }
                } else {
                    append(to: hooks, unit: unit) { Self.eventMember(event, group: group, indent: $0, unit: unit) }
                }
            }
            guard (try? JSONSerialization.jsonObject(with: Data(bytes))) is [String: Any] else {
                throw .unreadable("Morse couldn’t add its hooks to it.")
            }
        }

        // MARK: Text Morse writes

        /// One line, as the guide shows it.
        static func group(command: String) -> String {
            "{ \"hooks\": [{ \"type\": \"command\", \"timeout\": 5, \"command\": \(JSONText.quoted(command)) }] }"
        }

        static func eventMember(_ event: String, group: String, indent: String, unit: String) -> String {
            "\(JSONText.quoted(event)): [\n\(indent + unit)\(group)\n\(indent)]"
        }

        static func hooksMember(_ events: [String], group: String, indent: String, unit: String) -> String {
            let inner = indent + unit
            let members = events.map { inner + eventMember($0, group: group, indent: inner, unit: unit) }
            return "\"hooks\": {\n" + members.joined(separator: ",\n") + "\n\(indent)}"
        }

        // MARK: Reading

        private func root() throws(Failure) -> Node {
            var parser = Parser(bytes: bytes)
            guard let node = parser.document(), node.kind == .object else {
                throw .unreadable("It isn’t a JSON object.")
            }
            return node
        }

        /// `hooks`, if the file has one, checked to be the shape the tool reads.
        private func hooksObject(events: [String]) throws(Failure) -> Node? {
            guard let hooks = try root().member("hooks") else { return nil }
            guard hooks.kind == .object else { throw .unreadable("Its “hooks” isn’t an object.") }
            for event in events {
                if let list = hooks.member(event), list.kind != .array {
                    throw .unreadable("Its hooks for \(event) aren’t a list.")
                }
            }
            return hooks
        }

        private func commandOfMorse(_ hook: Node) -> String? {
            guard hook.kind == .object, let value = hook.member("command"), value.kind == .string,
                let command = json(value) as? String, command.contains(AgentHooks.helperSuffix)
            else { return nil }
            return command
        }

        private func json(_ node: Node) -> Any? {
            try? JSONSerialization.jsonObject(with: Data(bytes[node.start..<node.end]), options: .fragmentsAllowed)
        }

        // MARK: Editing

        /// Removes item `index` and the comma and space that joined it to the one before (or,
        /// for the first, after). The only item leaves its brackets empty.
        private mutating func delete(_ index: Int, in container: Node) {
            let spans = container.spans
            let range: Range<Int> =
                if spans.count == 1 {
                    container.startsInline ? spans[index] : (container.start + 1)..<(container.end - 1)
                } else if index == spans.count - 1 {
                    spans[index - 1].upperBound..<spans[index].upperBound
                } else {
                    spans[index].lowerBound..<spans[index + 1].lowerBound
                }
            bytes.removeSubrange(range)
        }

        /// Appends after the last item, on its own line at the items' indent, or on the same
        /// line when the container is written on one.
        private mutating func append(to container: Node, unit: String, _ text: (String) -> String) {
            let spans = container.spans
            guard let last = spans.last else {
                // Insert immediately after an existing opening bracket, leaving every original
                // byte in place. Containers created by eventMember/hooksMember always start
                // on a new line. Remove can therefore keep the pre-existing empty sections.
                let inner = indent(at: container.start) + unit
                bytes.insert(contentsOf: text(inner).utf8, at: container.start + 1)
                return
            }
            let multiline = bytes[container.start..<spans[0].lowerBound].contains(Parser.newline)
            let inner = multiline ? indent(at: spans[0].lowerBound) : indent(at: container.start) + unit
            let joint = multiline ? ",\n" + inner : ", "
            bytes.insert(contentsOf: Array((joint + text(inner)).utf8), at: last.upperBound)
        }

        /// The leading spaces or tabs of the line `position` is on.
        private func indent(at position: Int) -> String {
            var start = position
            while start > 0, bytes[start - 1] != Parser.newline { start -= 1 }
            var end = start
            while end < bytes.count, bytes[end] == 0x20 || bytes[end] == 0x09 { end += 1 }
            return String(decoding: bytes[start..<end], as: UTF8.self)
        }

        /// The file's own step of indent: its first key's, else two spaces.
        private func indentUnit(_ root: Node) -> String {
            guard let first = root.members.first,
                bytes[root.start..<first.keyStart].contains(Parser.newline)
            else { return "  " }
            let outer = indent(at: root.start)
            let inner = indent(at: first.keyStart)
            guard inner.hasPrefix(outer), inner.count > outer.count else { return "  " }
            return String(inner.dropFirst(outer.count))
        }
    }

    struct Node {
        enum Kind { case object, array, string, scalar }
        struct Member {
            let key: String
            let keyStart: Int
            let value: Node
        }

        var kind: Kind
        var start: Int
        var end: Int
        var members: [Member] = []
        var items: [Node] = []

        func member(_ key: String) -> Node? { members.last(where: { $0.key == key })?.value }

        var startsInline: Bool { spans.first?.lowerBound == start + 1 }

        /// Each item from its first byte to its last: a member from its key to its value's end.
        var spans: [Range<Int>] {
            kind == .object ? members.map { $0.keyStart..<$0.value.end } : items.map { $0.start..<$0.end }
        }
    }

    /// Finds where values start and end in JSON that `JSONSerialization` already accepted.
    struct Parser {
        static let newline: UInt8 = 0x0A
        static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D }

        let bytes: [UInt8]
        var at = 0

        mutating func document() -> Node? {
            let node = value()
            skipSpace()
            return at == bytes.count ? node : nil
        }

        private mutating func skipSpace() { while at < bytes.count, Self.isSpace(bytes[at]) { at += 1 } }

        private mutating func value() -> Node? {
            skipSpace()
            guard at < bytes.count else { return nil }
            let start = at
            switch bytes[at] {
            case UInt8(ascii: "{"):
                at += 1
                var node = Node(kind: .object, start: start, end: start)
                skipSpace()
                if at < bytes.count, bytes[at] == UInt8(ascii: "}") {
                    at += 1
                    node.end = at
                    return node
                }
                while true {
                    skipSpace()
                    let keyStart = at
                    guard skipString() else { return nil }
                    let key =
                        (try? JSONSerialization.jsonObject(
                            with: Data(bytes[keyStart..<at]), options: .fragmentsAllowed)) as? String ?? ""
                    skipSpace()
                    guard at < bytes.count, bytes[at] == UInt8(ascii: ":") else { return nil }
                    at += 1
                    guard let item = value() else { return nil }
                    node.members.append(.init(key: key, keyStart: keyStart, value: item))
                    skipSpace()
                    guard at < bytes.count else { return nil }
                    if bytes[at] == UInt8(ascii: ",") {
                        at += 1
                        continue
                    }
                    guard bytes[at] == UInt8(ascii: "}") else { return nil }
                    at += 1
                    node.end = at
                    return node
                }
            case UInt8(ascii: "["):
                at += 1
                var node = Node(kind: .array, start: start, end: start)
                skipSpace()
                if at < bytes.count, bytes[at] == UInt8(ascii: "]") {
                    at += 1
                    node.end = at
                    return node
                }
                while true {
                    guard let item = value() else { return nil }
                    node.items.append(item)
                    skipSpace()
                    guard at < bytes.count else { return nil }
                    if bytes[at] == UInt8(ascii: ",") {
                        at += 1
                        continue
                    }
                    guard bytes[at] == UInt8(ascii: "]") else { return nil }
                    at += 1
                    node.end = at
                    return node
                }
            case UInt8(ascii: "\""):
                guard skipString() else { return nil }
                return Node(kind: .string, start: start, end: at)
            default:
                let stops: Set<UInt8> = [UInt8(ascii: ","), UInt8(ascii: "]"), UInt8(ascii: "}")]
                while at < bytes.count, !stops.contains(bytes[at]), !Self.isSpace(bytes[at]) { at += 1 }
                return at > start ? Node(kind: .scalar, start: start, end: at) : nil
            }
        }

        private mutating func skipString() -> Bool {
            guard at < bytes.count, bytes[at] == UInt8(ascii: "\"") else { return false }
            at += 1
            while at < bytes.count {
                switch bytes[at] {
                case UInt8(ascii: "\\"): at += 2
                case UInt8(ascii: "\""):
                    at += 1
                    return true
                default: at += 1
                }
            }
            return false
        }
    }
}

enum SHA256Hex {
    static func of(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
