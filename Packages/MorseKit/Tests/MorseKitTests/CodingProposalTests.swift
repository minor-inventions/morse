import Foundation
import Testing

@testable import MorseCore

struct SampleProject {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var file: URL { root.appendingPathComponent("Checkout.swift") }
    var source: CodingSource { get throws { try CodingSource(project: root, file: file) } }

    init(_ code: String = "let pickup = 12\nlet express = 15\n") throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        try Data(code.utf8).write(to: file)
    }

    func close() { try? FileManager.default.removeItem(at: root) }
}

@Suite struct CodingProposalTests {
    let reply = #"""
        {"summary":"Remove the pickup fee.","edits":[{"before":"pickup = 12","after":"pickup = 0"}]}
        """#

    @Test("Applying and undoing keep extended attributes and file access rules")
    func metadata() throws {
        let project = try SampleProject()
        defer { project.close() }
        let path = project.file.path
        let key = "com.morse.test"
        let tag = Data("keep me".utf8)
        let written = tag.withUnsafeBytes { setxattr(path, key, $0.baseAddress, $0.count, 0, 0) }
        try #require(written == 0)
        let chmod = Process()
        chmod.executableURL = URL(fileURLWithPath: "/bin/chmod")
        chmod.arguments = ["+a", "everyone deny execute", path]
        try chmod.run()
        chmod.waitUntilExit()
        try #require(chmod.terminationStatus == 0)
        func rules() throws -> String {
            let acl = try #require(acl_get_file(path, ACL_TYPE_EXTENDED))
            defer { acl_free(UnsafeMutableRawPointer(acl)) }
            let text = try #require(acl_to_text(acl, nil))
            defer { acl_free(text) }
            return String(cString: text)
        }
        let original = try rules()
        try #require(original.contains("deny"))
        let change = try CodingProposal(answer: reply, source: project.source)
        for undo in [false, true] {
            if undo { try change.undo() } else { try change.apply() }
            var value = Data(count: tag.count)
            let count = value.withUnsafeMutableBytes { getxattr(path, key, $0.baseAddress, $0.count, 0, 0) }
            #expect(count == tag.count && value == tag)
            #expect(try rules() == original)
        }
    }

    @Test("Review never writes. Applying affects only the approved file and can be undone")
    func approve() throws {
        let project = try SampleProject()
        defer { project.close() }
        let original = try project.source
        let change = try CodingProposal(answer: reply, source: original)
        #expect(try project.source.contents == original.contents)
        #expect(change.edits.first?.line == 1)
        #expect(change.updated == "let pickup = 0\nlet express = 15\n")
        try change.apply()
        #expect(try project.source.contents == change.updated)
        try change.undo()
        #expect(try project.source.contents == original.contents)
    }

    @Test("Ambiguous, unknown, overlapping and empty edits never apply")
    func invalid() throws {
        let project = try SampleProject()
        defer { project.close() }
        let file = try project.source
        for edits in [
            #"{"before":"let","after":"var"}"#,
            #"{"before":"missing","after":"added"}"#,
            #"{"before":"pickup","after":"X"},{"before":"pickup = 12","after":"Y"}"#,
            #"{"before":"","after":"added"}"#, #"{"before":"12","after":"12"}"#, "",
        ] {
            let reply = #"{"summary":"fix","edits":[\#(edits)]}"#
            #expect(throws: CodingError.self) { try CodingProposal(answer: reply, source: file) }
        }
        #expect(try project.source.contents == file.contents)
    }

    @Test("A new test or an outside edit invalidates the reviewed change")
    func changesOnDisk() throws {
        let project = try SampleProject()
        defer { project.close() }
        let tests = project.root.appendingPathComponent("Tests.swift")
        try Data("let expected = 40".utf8).write(to: tests)
        let reference = try CodingSource(project: project.root, file: tests)
        let change = try CodingProposal(answer: reply, source: project.source)
        try Data("let expected = 42".utf8).write(to: tests)
        #expect(throws: CodingError.stale) { try change.apply(references: [reference]) }
        try change.source.verify()
        try change.apply()
        let tested = try change.verifyApplied()
        #expect(tested.contents == change.updated && tested.file == change.source.file)
        try Data("let result = 5".utf8).write(to: project.file)
        #expect(throws: CodingError.stale) { try change.verifyApplied() }
        #expect(throws: CodingError.stale) { try change.undo() }
        #expect(try project.source.contents == "let result = 5")
    }

    @Test("The reviewed bytes must still match, even if Unicode compares equal")
    func stale() throws {
        let project = try SampleProject("let pickup = 12 // café")
        defer { project.close() }
        let change = try CodingProposal(answer: reply, source: project.source)
        let edited = Data("let pickup = 12 // cafe\u{301}".utf8)
        try edited.write(to: project.file)
        #expect(throws: CodingError.stale) { try change.apply() }
        #expect(try Data(contentsOf: project.file) == edited)
    }

    @Test("Paths outside the project, symlinks, hidden files and binary data are refused")
    func limits() throws {
        let project = try SampleProject()
        defer { project.close() }
        let other = try SampleProject()
        defer { other.close() }
        let link = project.root.appendingPathComponent("Link.swift")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: other.file)
        let hidden = project.root.appendingPathComponent(".env")
        try Data("private".utf8).write(to: hidden)
        try Data([0, 1]).write(to: project.file)
        for url in [link, other.file, hidden, project.file] {
            #expect(throws: CodingError.self) { try CodingSource(project: project.root, file: url) }
        }
    }

    @Test("A read-only target can be reviewed but a writable parent cannot override its permissions")
    func readOnly() throws {
        let project = try SampleProject()
        defer { project.close() }
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: project.file.path)
        let change = try CodingProposal(answer: reply, source: project.source)
        #expect(throws: CodingError.cannotSave) { try change.apply() }
        #expect(try project.source.contents == change.source.contents)
    }
}
