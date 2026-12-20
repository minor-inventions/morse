import Foundation

/// One request and how it went, with anything Morse asked on the way.
struct Exchange: Codable, Identifiable, Equatable {
    struct Aside: Codable, Equatable { let question, answer: String }
    var id = UUID()
    let request: String
    var accountID: UUID?
    var asides: [Aside] = []
    var reply = ""
    var date = Date.now

    // Keep older and signed-out history on this phone, even after a new account connects.
    func canShare(with account: UUID?) -> Bool {
        account != nil && accountID == account && date.timeIntervalSinceNow > -3600
    }
}
