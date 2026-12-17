import AppKit

/// The runner can die between marking the clipboard and checking a paste. A separate
/// process keeps the original items in memory. Closing the pipe, even on a crash or
/// SIGKILL of the runner, ends the helper's wait and restores the clipboard.
final class LiveClipboard {
    static let markerType = NSPasteboard.PasteboardType("fyi.savi.morse.live-test.marker")
    static let marker = "morse live test: the clipboard before dictating"
    private let helper = Process()
    private let lifetime = Pipe()
    private let ready = Pipe()

    init(board: NSPasteboard, app: String = "") throws {
        helper.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        helper.arguments = ["--keep-clipboard", board.name.rawValue, app]
        helper.standardInput = lifetime
        helper.standardOutput = ready
        try helper.run()
    }

    /// The helper both saves and marks the board. Never proceed without its acknowledgement.
    func mark() throws {
        try lifetime.fileHandleForWriting.write(contentsOf: Data([1]))
        guard ready.fileHandleForReading.readData(ofLength: 1) == Data([1]) else {
            throw Failure.couldNotProtectClipboard
        }
    }

    func restore() throws {
        // An explicit finish means the runner already waited for the paste.
        try lifetime.fileHandleForWriting.write(contentsOf: Data([0]))
        try lifetime.fileHandleForWriting.close()
        helper.waitUntilExit()
        guard helper.terminationStatus == 0 else { throw Failure.couldNotRestoreClipboard }
    }

    enum Failure: Error { case couldNotProtectClipboard, couldNotRestoreClipboard }

    static func runHelperIfNeeded() {
        let args = CommandLine.arguments
        guard args.count == 4, args[1] == "--keep-clipboard" else { return }
        // A terminal interrupt can reach the whole process group.
        _ = setpgid(0, 0)
        for sig in [SIGINT, SIGTERM, SIGHUP, SIGPIPE] { signal(sig, SIG_IGN) }
        let board = NSPasteboard(name: NSPasteboard.Name(args[2]))
        let input = FileHandle.standardInput
        guard input.readData(ofLength: 1) == Data([1]) else { exit(0) }

        // Bind once to the exact Dev build the runner launched. Never look up a
        // replacement by name after the runner dies. Private-board tests have no app.
        var writer: NSRunningApplication?
        if board.name == .general {
            let path = URL(fileURLWithPath: args[3]).resolvingSymlinksInPath().path
            writer = NSRunningApplication.runningApplications(withBundleIdentifier: "fyi.savi.morse.dev")
                .first { $0.bundleURL?.resolvingSymlinksInPath().path == path }
            guard writer != nil else { exit(1) }
        }
        guard let saved = SavedClipboard(board) else { exit(1) }
        var finished = false
        repeat {
            board.prepareForNewContents(with: .currentHostOnly)
            guard board.setData(Data(), forType: markerType), board.setString(marker, forType: .string),
                (try? FileHandle.standardOutput.write(contentsOf: Data([1]))) != nil
            else { break }
            let request = input.readData(ofLength: 1)
            finished = request == Data([0])
            if request != Data([1]) { break }
        } while saved.ownsTestContents
        if !finished {
            // A killed runner can't wait for recognition. Stop the writer first,
            // then give a posted ⌘V the same settling time as a secure paste.
            if let writer, !writer.isTerminated {
                writer.terminate()
                let end = Date().addingTimeInterval(2)
                while !writer.isTerminated {
                    if Date() >= end { writer.forceTerminate() }
                    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
                }
            }
            Thread.sleep(forTimeInterval: 1.2)
        }
        exit(saved.restore() ? 0 : 1)
    }
}

private struct SavedClipboard {
    let board: NSPasteboard
    let items: [NSPasteboardItem]

    init?(_ board: NSPasteboard) {
        self.board = board
        let original = board.changeCount
        var copies: [NSPasteboardItem] = []
        let source = board.pasteboardItems ?? []
        guard !source.isEmpty || (board.types ?? []).isEmpty,
            !(board.types ?? []).contains(.init("org.nspasteboard.ConcealedType"))
        else { return nil }
        for item in source {
            let copy = NSPasteboardItem()
            for type in item.types {
                guard let data = item.data(forType: type), copy.setData(data, forType: type) else {
                    return nil
                }
            }
            copies.append(copy)
        }
        guard board.changeCount == original else { return nil }
        items = copies
    }

    /// Leave anything copied by the person using the Mac alone. MorseInsert marks
    /// its own pastes transient and auto-generated, including concealed ones.
    var ownsTestContents: Bool {
        let types = board.types ?? []
        return types.isEmpty
            || (types.contains(.init("org.nspasteboard.TransientType"))
                && types.contains(.init("org.nspasteboard.AutoGeneratedType")))
            || types.contains(LiveClipboard.markerType)
    }

    func restore() -> Bool {
        let count = board.changeCount
        guard ownsTestContents, count == board.changeCount else { return true }
        board.prepareForNewContents(with: .currentHostOnly)
        return items.isEmpty || board.writeObjects(items)
    }
}
