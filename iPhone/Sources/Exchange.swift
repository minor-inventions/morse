import Foundation

/// One request and how it went, with anything Morse asked on the way.
struct Exchange: Codable, Identifiable, Equatable {
    struct Aside: Codable, Equatable { let question, answer: String }
    var id = UUID()
    let request: String
    var asides: [Aside] = []
    var reply = ""
    var date = Date.now
}
