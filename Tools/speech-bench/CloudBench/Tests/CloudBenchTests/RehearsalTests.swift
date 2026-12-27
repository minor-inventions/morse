import Foundation
import Testing

@testable import CloudBench

@Suite struct RehearsalTests {
    @Test(arguments: ["", "abc", "0", "-1", "65536", "9999999999999999999999999"])
    func invalidPortCannotSelectProvider(_ port: String) {
        let url = URL(string: "https://example.invalid/path")!
        #expect(throws: CloudFailure.self) { try Catalog.local(url, port: port) }
    }

    @Test func onlyUnsetUsesProvider() throws {
        let url = URL(string: "https://example.invalid/path?q=1")!
        #expect(try Catalog.local(url, port: nil) == url)
        #expect(try Catalog.local(url, port: "1").absoluteString == "http://127.0.0.1:1/path?q=1")
        let socket = URL(string: "wss://example.invalid/live")!
        #expect(try Catalog.local(socket, port: "65535").absoluteString == "ws://127.0.0.1:65535/live")
    }
}
