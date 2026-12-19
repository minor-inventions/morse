import MorseSearch
import SwiftUI

struct FileSettings: View {
    let model: AppModel
    private var files: LocalFiles { model.localFiles }
    @State private var setup = false
    @State private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x12) {
            Hairline()
            HStack {
                Text("File search").font(Look.rowTitle)
                Spacer()
                if files.configured {
                    Button("Search…") { model.fileWindow.show(files, query: "") }.settingsLink()
                }
            }
            FileSearchNotice()
            if files.configured || files.status == .failed {
                FileIndexStatus(files: files)
            }
            if files.configured {
                Toggle("Apple Photos", isOn: Binding(get: { files.includesPhotos }, set: files.includePhotos))
                    .toggleStyle(.checkbox)
                    .disabled(AppDefaults.snapshotting || !AppDefaults.launch.acceptsInput)
            }
            if !files.folders.isEmpty {
                DisclosureGroup {
                    ForEach(files.folders, id: \.path) { folder in
                        path(folder, excluded: false)
                    }
                    ForEach(files.exclusions, id: \.path) { folder in
                        path(folder, excluded: true)
                    }
                } label: {
                    Text(folderSummary).font(Look.bodyMedium)
                }
            }
            if files.invalidFolder {
                Text("Choose a specific local folder. Exclusions must be inside a searchable folder.").settingsNote()
            }
            HStack(spacing: Look.Space.x12) {
                if !files.configured {
                    Button("Set up file search…") { setup = true }.morseButton()
                } else {
                    Button("Add folder…") { chooseFolder(files) }.morseButton()
                    Button(files.paused ? "Resume" : "Pause") { files.togglePause() }.settingsLink()
                    Menu("More") {
                        Button("Exclude subfolder…") { chooseFolder(files, excluding: true) }.disabled(
                            files.folders.isEmpty)
                        Button("Refresh index") { files.refresh() }.disabled(files.paused)
                        Divider()
                        Button("Clear file index…", role: .destructive) { confirming = true }
                    }.fixedSize()
                }
            }
            .disabled(AppDefaults.snapshotting || !AppDefaults.launch.acceptsInput)
            .sheet(isPresented: $setup) { FileSetupSheet(files: files) }
            .confirmationDialog("Clear the file index and forget your selections?", isPresented: $confirming) {
                Button("Clear file index", role: .destructive) { files.clear() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your files and photos will stay where they are.")
            }
        }
    }

    private var folderSummary: String {
        let count = files.folders.count
        let summary = count == 1 ? "1 folder" : "\(count) folders"
        return files.exclusions.isEmpty ? summary : summary + " · \(files.exclusions.count) excluded"
    }

    private func path(_ folder: URL, excluded: Bool) -> some View {
        HStack(spacing: Look.Space.x8) {
            Image(systemName: excluded ? "folder.badge.minus" : "folder").accessibilityHidden(true)
            Text((excluded ? "Excluded · " : "") + (folder.path as NSString).abbreviatingWithTildeInPath)
                .font(Look.callout).lineLimit(1).truncationMode(.middle).help(folder.path)
            Spacer()
            Button(excluded ? "Include" : "Remove") { files.remove(folder) }
                .settingsLink().accessibilityLabel((excluded ? "Include " : "Remove ") + folder.lastPathComponent)
        }
    }
}

@MainActor
func chooseFolder(_ files: LocalFiles, excluding: Bool = false) {
    pickDirectory(excluding: excluding) { files.add($0, excluding: excluding) }
}

@MainActor
func pickDirectory(excluding: Bool, selected: @escaping @MainActor (URL) -> Void) {
    guard AppDefaults.launch.acceptsInput, !AppDefaults.snapshotting else { return }
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.canCreateDirectories = false
    panel.prompt = excluding ? "Exclude folder" : "Add folder"
    panel.message =
        excluding
        ? "Choose a subfolder to leave out of local search."
        : "Morse will index names and supported document text in this folder and its subfolders on this Mac."
    panel.begin { response in
        if response == .OK, let url = panel.url { selected(url) }
    }
}

struct FileIndexStatus: View {
    let files: LocalFiles

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            if files.needsPhotoAccess {
                Text("Allow Morse in System Settings → Privacy & Security → Photos.")
            }
            HStack {
                switch files.status {
                case .empty:
                    Text("No sources selected")
                case .scanning(let count):
                    ProgressView().controlSize(.small).accessibilityLabel("Scanning")
                    Text("Scanning · \(count) items")
                case .embedding(let done, let total):
                    ProgressView(value: Double(done), total: Double(total))
                        .frame(maxWidth: Look.windowButtonsWidth).accessibilityLabel("Indexing by meaning")
                    Text("Indexing by meaning · \(done) of \(total)")
                case .media(let current, let count, let percent):
                    ProgressView(value: Double(percent), total: 100)
                        .frame(maxWidth: Look.windowButtonsWidth).accessibilityLabel("Indexing video and audio")
                    Text("Video and audio · \(current) of \(count) · \(percent)%")
                case .paused(let count):
                    Text("Paused · \(count) items")
                case .ready(let count):
                    Text(
                        files.semantic
                            ? "\(count) items · Search by name, words or meaning"
                            : "\(count) items · Search by name or words")
                case .incomplete(let count):
                    Text("\(count) items · Some items couldn’t be read")
                case .keywords(let count):
                    Text("\(count) items · Search by meaning unavailable")
                case .failed:
                    Text("Couldn’t update file search. Check folder access and free space.")
                }
            }
        }
        .font(Look.callout).foregroundStyle(Look.windowHint)
    }
}
