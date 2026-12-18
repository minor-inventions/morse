import Foundation
import Testing

@testable import MorseCore
@testable import MorseShell

@Suite("Launch time")
struct LaunchTests {
    @Test func countsFromWhenThisProcessStarted() throws {
        let now = try #require(Launch.milliseconds())
        #expect(now >= 0)
        // This test process started well under a day ago, and a second from now is a second later.
        #expect(now < 86_400_000)
        let later = try #require(Launch.milliseconds(until: Date().addingTimeInterval(1)))
        #expect(later - now >= 990)
    }
}
