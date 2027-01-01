import AppKit
import MorseMeetings
import MorseSearch
import MorseSpeech
import SwiftUI

/// Finds apps, meetings, files, photos and recordings on this Mac. Results stay in a local, non-restorable window.
/// Only a click or Return can open one.
@MainActor
final class FileSearchWindow: NSObject, NSWindowDelegate {
    private(set) var window: NSWindow?
    /// The app in front when search opened. Closing the window gives it the keyboard back,
    /// unless another Morse window is open.
    private var previous: NSRunningApplication?

    func close() { window?.close() }

    /// `installed`: made-up apps for a picture of the window. Otherwise the ones on this Mac.
    func show(
        _ files: LocalFiles, library: LocalLibrary, embeddings: AppEmbeddings, meetings: MeetingDesk,
        query: String = "", installed: [InstalledApp]? = nil
    ) {
        if !files.monitoring { files.refreshIfIdle() }
        if let front = NSWorkspace.shared.frontmostApplication, front != .current { previous = front }
        let panel = window ?? make(files, library, embeddings, meetings, query, installed)
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    private func make(
        _ files: LocalFiles, _ library: LocalLibrary, _ embeddings: AppEmbeddings, _ meetings: MeetingDesk,
        _ query: String, _ installed: [InstalledApp]?
    ) -> NSWindow {
        let panel = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: Look.formWidth, height: Look.settingsHeight),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: true)
        panel.title = "Search this Mac"
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.delegate = self
        panel.contentView = NSHostingView(
            rootView: SearchResults(
                files: files, library: library, embeddings: embeddings, meetings: meetings, text: query,
                installed: installed ?? [], looksForApps: installed == nil
            ) { [weak self, weak panel] opened in
                // A slow launch can outlive its window. Leave one opened since alone.
                guard let self, let panel, panel === window else { return }
                // What they opened stays in front.
                if opened { previous = nil }
                close()
            })
        panel.center()
        window = panel
        return panel
    }

    func windowWillClose(_ notification: Notification) {
        window?.contentView = nil
        window = nil
        let othersOpen = NSApp.windows.contains {
            $0 !== notification.object as? NSWindow && $0.isVisible && $0.canBecomeMain
        }
        if NSApp.isActive, !othersOpen, let previous {
            NSApp.yieldActivation(to: previous)
            previous.activate()
        }
        previous = nil
    }
}

private struct SearchResults: View {
    let files: LocalFiles
    let library: LocalLibrary
    let embeddings: AppEmbeddings
    let meetings: MeetingDesk
    @State var text: String
    @State var installed: [InstalledApp]
    let looksForApps: Bool
    /// True after opening an app or a meeting.
    let close: (Bool) -> Void
    @State private var appMatches = AppMatches()
    @State private var finder = MeetingFinder()
    /// Return was pressed for this before the list of apps was ready.
    @State private var opensWhenListed: String?
    @State private var unopened: String?
    @State private var matches: [FileItem] = []
    @State private var setup = false
    @State private var looking = false
    @State private var failed = false
    @State private var revealFailed = false
    @State private var playback: FileItem?
    @State private var matching = false
    @FocusState private var focused: Bool

    private struct Lookup: Equatable {
        let query: String
        let revision: Int
        let photos: Int
    }

    @State private var displayed: Lookup?
    private var lookup: Lookup {
        Lookup(query: text, revision: files.revision, photos: files.photoRevision)
    }

    private struct Refresh: Equatable {
        let lookup: Lookup
        let results: Int
    }

    private var apps: [InstalledApp] { appMatches.shown(for: text, in: installed, index: appIndex) }

    /// The search model on this Mac: nil until it's downloaded and search is on.
    private var appIndex: Int? { files.enabled ? library.appIndex?.run : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x12) {
            TextField("Search apps, meetings, files, photos and recordings", text: $text)
                .textFieldStyle(.roundedBorder).focused($focused)
                .onAppear { focused = true }
                .onSubmit {
                    // Fast typing can report its last change after Return.
                    tell()
                    if looksForApps, installed.isEmpty, !finder.picked {
                        opensWhenListed = text
                    } else {
                        finder.handle(.submit)
                    }
                }
                .onKeyPress(keys: [.upArrow, .downArrow]) { key in
                    // Typing Japanese or Chinese, they choose a spelling.
                    if (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() == true { return .ignored }
                    finder.handle(key.key == .upArrow ? .up : .down)
                    if finder.picked { opensWhenListed = nil }
                    if let line = finder.chosenLine {
                        AccessibilityNotification.Announcement(line.aloud).post()
                    } else if apps.indices.contains(finder.chosen) {
                        AccessibilityNotification.Announcement("Open " + apps[finder.chosen].name).post()
                    }
                    return .handled
                }
                .onChange(of: text, initial: true) {
                    if opensWhenListed != text { opensWhenListed = nil }
                    tell()
                }
                .onChange(of: apps) { tell() }
            if !apps.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(apps.enumerated()), id: \.element.id) { index, app in
                        AppMatch(app: app, chosen: index == finder.chosen) { open(app) }
                    }
                }
            }
            if !finder.lines.isEmpty {
                MeetingMatches(finder: finder)
            } else if finder.failed {
                Text("Couldn’t search your meetings.").settingsNote()
            }
            HStack {
                if files.enabled { FileIndexStatus(files: files) }
                Spacer()
                if matching {
                    ProgressView().controlSize(.small).accessibilityLabel("Finding related files")
                }
            }
            Hairline()
            Group {
                if !files.enabled && files.configured {
                    ContentUnavailableView {
                        Label("Search this Mac is off", systemImage: "magnifyingglass")
                    } actions: {
                        Button("Turn on search") { files.setEnabled(true) }.morseButton()
                    }
                } else if !files.configured {
                    ContentUnavailableView {
                        Label("Set up file search", systemImage: "folder")
                    } description: {
                        Text("Choose folders or Apple Photos to search on this Mac.")
                    } actions: {
                        Button("Set up search…") { setup = true }.morseButton()
                    }
                } else if looking {
                    ProgressView("Searching…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if failed {
                    ContentUnavailableView("Search unavailable", systemImage: "exclamationmark.triangle")
                } else if matches.isEmpty {
                    ContentUnavailableView(
                        apps.isEmpty && finder.lines.isEmpty ? "No matches" : "No matching files",
                        systemImage: "magnifyingglass")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(matches) { item in
                                HStack(spacing: Look.Space.x12) {
                                    if item.isImage {
                                        FileThumbnail(files: files, item: item)
                                    } else if item.isMedia {
                                        Image(systemName: item.kind == "video" ? "film" : "waveform")
                                            .frame(width: Look.Row.regular).accessibilityHidden(true)
                                    }
                                    ModelLine(
                                        title: item.url.lastPathComponent,
                                        detail: item.isPhoto
                                            ? "Apple Photos"
                                            : (item.url.deletingLastPathComponent().path as NSString)
                                                .abbreviatingWithTildeInPath
                                    ) {
                                        if item.isMedia {
                                            Button {
                                                playback = item
                                            } label: {
                                                Label(
                                                    item.moment.map { "Play at " + $0.time } ?? "Play",
                                                    systemImage: "play.fill")
                                            }.settingsLink().help(
                                                item.moment?.track == .sound ? "Matches the audio" : "Play recording")
                                        }
                                        if item.isPhoto {
                                            Button("Open in Photos") {
                                                Task { await openPhoto(item) }
                                            }.settingsLink().accessibilityLabel(
                                                "Open " + item.url.lastPathComponent + " in Photos")
                                        } else {
                                            Button("Show in Finder") {
                                                guard files.canReveal(item) else {
                                                    matches.removeAll { $0.id == item.id }
                                                    return
                                                }
                                                NSWorkspace.shared.activateFileViewerSelecting([item.url])
                                            }.settingsLink().accessibilityLabel(
                                                "Show " + item.url.lastPathComponent + " in Finder")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(Look.Space.x20)
        .frame(minWidth: Look.formWidth * 0.7, minHeight: Look.settingsHeight / 2)
        .onExitCommand { close(false) }
        .onChange(of: meetings.notes.all, initial: true) { useMeetings() }
        .onChange(of: meetings.notes.prints.revision) { useMeetings() }
        .onChange(of: finder.outcome) { act() }
        .onDisappear { finder.stop() }
        .task {
            guard looksForApps else { return }
            installed = await AppInventory.installed()
            if !Task.isCancelled, opensWhenListed == text {
                tell()
                finder.handle(.submit)
            }
            opensWhenListed = nil
        }
        .task(id: AppMatches.Lookup(text, in: installed, index: appIndex)) { await describe() }
        .sheet(isPresented: $setup) { FileSetupSheet(files: files, library: library) }
        .sheet(item: $playback) { item in
            MediaPreview(files: files, item: item)
        }
        .onChange(of: files.revision) { playback = nil }
        .onChange(of: files.photoRevision) { if playback?.isPhoto == true { playback = nil } }
        .alert(
            "Couldn’t open \(unopened ?? "the app")",
            isPresented: Binding(get: { unopened != nil }, set: { if !$0 { unopened = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check that it’s still on this Mac.")
        }
        .alert("Couldn’t open this photo", isPresented: $revealFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check that the photo is still available and Morse has access to Photos.")
        }
        .task(id: Refresh(lookup: lookup, results: files.resultsRevision)) {
            if displayed != lookup {
                displayed = lookup
                matches = []
            }
            failed = false
            looking = matches.isEmpty
            matching = false
            do {
                try await Task.sleep(for: .milliseconds(160))
                let exact = try await files.search(text, byMeaning: false)
                try Task.checkCancellation()
                let semantic = files.semantic && !text.isEmpty && exact.count < 30
                if !semantic || matches.isEmpty { matches = exact }
                if semantic {
                    looking = matches.isEmpty
                    matching = !looking
                    let found = try await files.search(text)
                    try Task.checkCancellation()
                    matches = found
                }
            } catch {
                if Task.isCancelled { return }
                failed = matches.isEmpty
            }
            looking = false
            matching = false
        }
    }

    private func describe() async {
        let query = text
        guard let index = library.appIndex, let lookup = AppMatches.Lookup(query, in: installed, index: appIndex)
        else { return }
        do {
            try await Task.sleep(for: .milliseconds(160))
            let found = try await AppSearch.described(query, in: installed) { [embeddings] request, descriptions in
                try await index.search { try await embeddings.scores(request, descriptions: descriptions) }
            }
            try Task.checkCancellation()
            appMatches.found(found, for: lookup)
        } catch {}
    }

    private func useMeetings() { finder.use(meetings.notes.all, prints: meetings.notes.prints) }

    private func tell() {
        finder.handle(.typed(text))
        finder.handle(.ready(apps.count))
    }

    private func act() {
        switch finder.outcome {
        case .ready(let index): if apps.indices.contains(index) { open(apps[index]) }
        case .line(let line):
            meetings.open(line.meeting, at: line.line)
            close(true)
        case .closed: close(false)
        case nil: break
        }
    }

    private func open(_ app: InstalledApp) {
        Task {
            if await app.open() {
                close(true)
            } else {
                installed.removeAll { $0 == app }
                unopened = app.name
                finder.again()
                tell()
            }
        }
    }

    private func openPhoto(_ item: FileItem) async {
        guard let url = await files.photoLink(item),
            let photos = NSWorkspace.shared.urlForApplication(
                withBundleIdentifier: "com.apple.Photos")
        else { revealFailed = true; return }
        do {
            _ = try await NSWorkspace.shared.open([url], withApplicationAt: photos, configuration: .init())
        } catch { revealFailed = true }
    }
}

private struct FileThumbnail: View {
    let files: LocalFiles
    let item: FileItem
    @State private var preview: FileImage?

    var body: some View {
        Group {
            if let preview {
                Image(decorative: preview.pixels, scale: 1).resizable().scaledToFit()
            } else {
                Image(systemName: "photo").foregroundStyle(Look.windowHint)
            }
        }
        .frame(width: Look.Row.regular, height: Look.Row.regular)
        .accessibilityHidden(true)
        .task(id: item.modified) {
            preview = await files.thumbnail(item)
        }
    }
}
