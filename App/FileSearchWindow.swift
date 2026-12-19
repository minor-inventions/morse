import AVKit
import MorseDo
import MorseSearch
import MorseSpeech
import SwiftUI

extension AppModel {
    var fileLookup: AgentRun.ShowFiles {
        { [weak self] request in
            guard let self, !Task.isCancelled, !AppDefaults.snapshotting else { return }
            closeChat()
            fileWindow.show(localFiles, query: request.text, library: library)
        }
    }
}

/// Results stay in a local, non-restorable window. Only a click can reveal a result in Finder or Photos.
@MainActor
final class FileSearchWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?

    func close() { window?.close() }

    func show(_ files: LocalFiles, query: String, library: LocalLibrary) {
        let panel =
            window
            ?? NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: Look.formWidth, height: Look.settingsHeight),
                styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: true)
        if window == nil {
            panel.title = "Search files"
            panel.isReleasedWhenClosed = false
            panel.isRestorable = false
            panel.delegate = self
            panel.center()
            window = panel
        }
        if !files.monitoring { files.refreshIfIdle() }
        panel.contentView = NSHostingView(rootView: FileResults(files: files, library: library, text: query))
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        window?.contentView = nil
        window = nil
    }
}

private struct FileResults: View {
    let files: LocalFiles
    let library: LocalLibrary
    @State var text: String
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

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x12) {
            TextField("Search files, photos and recordings", text: $text)
                .textFieldStyle(.roundedBorder).focused($focused)
                .onAppear { focused = true }
            HStack {
                if files.enabled { FileIndexStatus(files: files) }
                Spacer()
                if matching {
                    ProgressView().controlSize(.small).accessibilityLabel("Finding related files")
                }
            }
            Hairline()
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
                ContentUnavailableView("No matches", systemImage: "magnifyingglass")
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
        .padding(Look.Space.x20)
        .frame(minWidth: Look.formWidth * 0.7, minHeight: Look.settingsHeight / 2)
        .onAppear { if !files.configured { setup = true } }
        .sheet(isPresented: $setup) { FileSetupSheet(files: files, library: library) }
        .sheet(item: $playback) { item in
            MediaPreview(files: files, item: item)
        }
        .onChange(of: files.revision) { playback = nil }
        .onChange(of: files.photoRevision) { if playback?.isPhoto == true { playback = nil } }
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

private struct MediaPreview: View {
    let files: LocalFiles
    let item: FileItem
    @State private var player: AVPlayer?
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: Look.Space.x12) {
            HStack {
                Text(item.url.lastPathComponent).font(Look.rowTitle).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Done") { dismiss() }.morseButton().keyboardShortcut(.cancelAction)
            }
            if let player {
                VideoPlayer(player: player)
                    .frame(height: item.kind == "video" ? Look.formWidth * 9 / 16 : Look.Row.regular * 2)
            } else if failed {
                Text("Can’t play this recording. Check that it’s still available on this Mac.").settingsNote()
            } else {
                ProgressView("Loading recording…")
            }
        }
        .frame(width: Look.formWidth)
        .padding(Look.Space.x16)
        .task {
            guard let ready = await files.player(for: item), !Task.isCancelled else { failed = true; return }
            player = ready
            ready.play()
        }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }
}
