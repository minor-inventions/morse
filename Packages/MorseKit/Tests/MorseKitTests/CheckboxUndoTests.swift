import AppKit
import Foundation
import Testing

/// Phase 12b. This disposable app can atomically compare a revision and set a
/// value. An arbitrary Accessibility checkbox cannot promise either property.
@MainActor
@Suite struct CheckboxUndoTests {
    private struct Snapshot: Equatable {
        let id: UUID
        let revision: Int
        let checked: Bool
    }

    @MainActor private final class Fixture {
        private let box = NSButton(checkboxWithTitle: "Show details", target: nil, action: nil)
        private let id = UUID()
        private var revision = 0
        private(set) var writes = 0
        private(set) var reads = 0
        var readable = true
        var versioned = true

        var checked: Bool { box.state == .on }

        func read() -> Snapshot? {
            reads += 1
            guard readable, versioned, box.state != .mixed else { return nil }
            return Snapshot(id: id, revision: revision, checked: checked)
        }

        func userToggle() {
            box.state = checked ? .off : .on
            revision += 1
        }

        /// The app owns the revision. There is no suspension between the check and write.
        func set(_ value: Bool, matching expected: Snapshot) -> Bool {
            guard versioned, expected.id == id, expected.revision == revision,
                expected.checked == checked, value != checked
            else { return false }
            box.state = value ? .on : .off
            revision += 1
            writes += 1
            return true
        }
    }

    private enum Result { case restored, refused, unknown }

    @MainActor private final class Session {
        private var last: (before: Bool, after: Snapshot)?

        func change(_ app: Fixture, to value: Bool, afterWrite: () -> Void = {}) {
            last = nil
            guard let before = app.read(), app.set(value, matching: before) else { return }
            afterWrite()
            guard let after = app.read(), after.id == before.id, after.revision == before.revision + 1,
                after.checked == value
            else { return }
            last = (before.checked, after)
        }

        func undo(_ app: Fixture, beforeWrite: () -> Void = {}, afterWrite: () -> Void = {}) -> Result {
            guard let change = last else { return .refused }
            last = nil
            guard app.read() == change.after else { return .refused }
            beforeWrite()
            guard app.set(change.before, matching: change.after) else { return .refused }
            afterWrite()
            guard let result = app.read(), result.id == change.after.id,
                result.revision == change.after.revision + 1, result.checked == change.before
            else { return .unknown }
            return .restored
        }
    }

    @Test(arguments: [false, true])
    func restoreOnce(initial: Bool) {
        let app = Fixture()
        if initial { app.userToggle() }
        let session = Session()
        session.change(app, to: !initial)
        #expect(app.checked == !initial)
        let reads = app.reads
        #expect(session.undo(app) == .restored)
        #expect(app.reads == reads + 2)
        #expect(session.undo(app) == .refused)
        #expect(app.checked == initial)
        #expect(app.writes == 2)
    }

    @Test(arguments: [1, 2])
    func userInterference(toggles: Int) {
        let app = Fixture()
        let session = Session()
        session.change(app, to: true)
        for _ in 0..<toggles { app.userToggle() }
        #expect(session.undo(app) == .refused)
        #expect(app.checked == (toggles == 2))
        #expect(app.writes == 1)
    }

    @Test func raceAfterRead() {
        let app = Fixture()
        let session = Session()
        session.change(app, to: true)
        let result = session.undo(
            app,
            beforeWrite: {
                app.userToggle(); app.userToggle()
            })
        #expect(result == .refused)
        #expect(app.checked && app.writes == 1)
    }

    @Test func replacementOrNewSession() {
        let app = Fixture()
        let other = Fixture()
        let session = Session()
        session.change(app, to: true)
        other.userToggle()
        #expect(Session().undo(app) == .refused)
        #expect(session.undo(other) == .refused)
        #expect(app.writes == 1 && other.writes == 0)
    }

    @Test func missingRevision() {
        let app = Fixture()
        let session = Session()
        session.change(app, to: true)
        app.versioned = false
        #expect(session.undo(app) == .refused)
        app.versioned = true
        #expect(session.undo(app) == .refused)
        #expect(app.checked && app.writes == 1)
    }

    @Test func uncertainOriginal() {
        let app = Fixture()
        let session = Session()
        session.change(
            app, to: true,
            afterWrite: {
                app.userToggle(); app.userToggle()
            })
        #expect(session.undo(app) == .refused)
        #expect(app.checked && app.writes == 1)
    }

    @Test(arguments: [false, true])
    func uncertainInverse(interference: Bool) {
        let app = Fixture()
        let session = Session()
        session.change(app, to: true)
        let result = session.undo(
            app,
            afterWrite: {
                if interference { app.userToggle(); app.userToggle() } else { app.readable = false }
            })
        #expect(result == .unknown)
        app.readable = true
        #expect(session.undo(app) == .refused)
        #expect(!app.checked && app.writes == 2)
    }
}
