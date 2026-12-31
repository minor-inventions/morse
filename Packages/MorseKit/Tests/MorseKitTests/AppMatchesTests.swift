import Foundation
import Testing

@testable import MorseSearch

@Suite("Apps shown for a search") struct AppMatchesTests {
    private let apps = ["TablePlus", "Preview"].map {
        InstalledApp(url: URL(fileURLWithPath: "/Applications/\($0).app"), info: [:])
    }
    private let typed = "database manager"

    @Test("A description's matches go when search is turned off, and it's looked up again when it's back")
    func availability() throws {
        var matches = AppMatches()
        let first = try #require(AppMatches.Lookup(typed, in: apps, index: 0))
        matches.found([apps[0]], for: first)
        #expect(matches.shown(for: typed, in: apps, index: 0) == [apps[0]])
        // Off, or the model was removed.
        #expect(AppMatches.Lookup(typed, in: apps, index: nil) == nil)
        #expect(matches.shown(for: typed, in: apps, index: nil).isEmpty)
        // On again: a new lookup, and the old matches don't count for it.
        let second = try #require(AppMatches.Lookup(typed, in: apps, index: 1))
        #expect(second != first)
        #expect(matches.shown(for: typed, in: apps, index: 1).isEmpty)
        // One that finishes late can't show either.
        matches.found([apps[0]], for: first)
        #expect(matches.shown(for: typed, in: apps, index: 1).isEmpty)
        matches.found([apps[0]], for: second)
        #expect(matches.shown(for: typed, in: apps, index: 1) == [apps[0]])
    }

    @Test("Matches count only for the words and apps they were found for")
    func identity() throws {
        var matches = AppMatches()
        matches.found([apps[0]], for: try #require(AppMatches.Lookup(typed, in: apps, index: 0)))
        #expect(matches.shown(for: "app for photos", in: apps, index: 0).isEmpty)
        #expect(matches.shown(for: typed, in: [apps[1]], index: 0).isEmpty)
    }

    @Test("Names match with search off, and never ask the model")
    func names() {
        for index in [nil, 0] {
            #expect(AppMatches().shown(for: "table", in: apps, index: index) == [apps[0]])
            #expect(AppMatches.Lookup("table", in: apps, index: index) == nil)
        }
    }
}
