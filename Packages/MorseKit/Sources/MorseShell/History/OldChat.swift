import Foundation

/// A chat with the Assistant, which earlier versions of Morse kept beside dictations and this one
/// no longer has. Never shown. It stays exactly as written until it's as old as chats were ever
/// kept, or the user clears history.
// ponytail: remove 30 days after every supported version is one without the Assistant.
struct OldChat: Codable, Sendable, Equatable {
    let id: Int
    let date: Date
    private var fields: [String: JSONValue]

    init(from decoder: any Decoder) throws {
        let fields = try decoder.singleValueContainer().decode([String: JSONValue].self)
        let isChat = ["answer", "steps"].contains { fields[$0] != nil && fields[$0] != .null }
        guard isChat, case .number(let id) = fields["id"], case .number(let date) = fields["date"],
            let whole = Int(exactly: id)
        else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a chat"))
        }
        self.fields = fields
        self.id = whole
        self.date = Date(timeIntervalSinceReferenceDate: date)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(fields)
    }

    /// What it did and typed goes after a week, like a dictation. The conversation stays longer.
    var hasDetails: Bool {
        if case .list(let steps) = fields["steps"], !steps.isEmpty { return true }
        return fields["fullTyping"] != nil
    }

    mutating func dropDetails() {
        if fields["steps"] != nil { fields["steps"] = .list([]) }
        fields["fullTyping"] = nil
    }
}

private enum JSONValue: Codable, Sendable, Equatable {
    case null, flag(Bool), number(Double), text(String), list([JSONValue]), object([String: JSONValue])

    init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() {
            self = .null
        } else if let flag = try? value.decode(Bool.self) {
            self = .flag(flag)
        } else if let number = try? value.decode(Double.self) {
            self = .number(number)
        } else if let text = try? value.decode(String.self) {
            self = .text(text)
        } else if let list = try? value.decode([JSONValue].self) {
            self = .list(list)
        } else {
            self = .object(try value.decode([String: JSONValue].self))
        }
    }

    func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .null: try value.encodeNil()
        case .flag(let flag): try value.encode(flag)
        case .number(let number): try value.encode(number)
        case .text(let text): try value.encode(text)
        case .list(let list): try value.encode(list)
        case .object(let object): try value.encode(object)
        }
    }
}
