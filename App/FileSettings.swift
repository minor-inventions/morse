import MorseSearch
import MorseSpeech
import SwiftUI

struct SearchSwitch: View {
    let model: AppModel
    @State private var setup = false
    private var files: LocalFiles { model.localFiles }

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x6) {
            SwitchRow(
                "Search this Mac",
                isOn: Binding(
                    get: { files.enabled },
                    set: { value in
                        if value && !files.canResume(hasModel: model.ready(.appSearch)) {
                            setup = true
                        } else {
                            files.setEnabled(value)
                        }
                    })
            )
            .disabled(AppDefaults.snapshotting || !AppDefaults.launch.acceptsInput)
            .sheet(isPresented: $setup) { FileSetupSheet(files: files, library: model.library) }
            if files.status == .failed && !files.enabled { FileIndexStatus(files: files) }
        }
    }
}

struct FileSettings: View {
    let model: AppModel
    private var files: LocalFiles { model.localFiles }
    @State private var confirming = false
    @State private var setup = false

    var body: some View {
        SearchSwitch(model: model)
            .labeledContentStyle(RowLabeledContentStyle())
        if files.enabled {
            if files.configured {
                HStack(spacing: Look.Space.x12) {
                    FileIndexStatus(files: files)
                    Spacer(minLength: 0)
                    Button(files.paused ? "Resume" : "Pause") { files.togglePause() }.morseButton()
                }
            }
            sources
        } else {
            Text(offDetail).settingsNote()
        }
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            Text("On this Mac").font(Look.groupLabel).accessibilityAddTraits(.isHeader)
            Hairline()
            ModelLine(title: "Search model", detail: modelDetail) {
                if model.localFiles.enabled && model.ready(.appSearch) {
                    SearchIndexControl(index: model.library.appIndex)
                } else if !model.ready(.appSearch) && files.enabled {
                    DownloadControl(model: model, asset: .appSearch)
                }
                Button("Manage…") { MainWindow.settings.push(.local) }.settingsLink()
                    .accessibilityLabel("Manage EmbeddingGemma 2 in Local models")
            }
        }
        switch files.clearFailure {
        case .settings:
            Text(
                "Morse couldn’t save your search settings. The index is unchanged. Check folder access and free space, then try Clear index again."
            ).settingsNote()
        case .deletion:
            Text("Morse couldn’t delete all meeting search data. Check folder access, then try Clear index again.")
                .settingsNote()
        case nil: EmptyView()
        }
        HStack(spacing: Look.Space.x12) {
            SearchPrivacyLink()
            Spacer()
            if files.configured || model.meetings.notes.prints.kept || files.clearFailure != nil {
                Button("Clear index…", role: .destructive) { confirming = true }.settingsLink()
                    .confirmationDialog(
                        "Clear the index and turn off search?", isPresented: $confirming, titleVisibility: .visible
                    ) {
                        Button("Clear index", role: .destructive) {
                            files.clear { try model.meetings.notes.prints.clear() }
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text(
                            "Morse will forget your locations. Your files, photos, meetings and downloaded model stay on this Mac."
                        )
                    }
            }
        }
    }

    private var offDetail: String {
        if files.configured { return "Search is off. Your index and locations are saved." }
        if !files.hasSetup { return "Turn on search to choose folders, developer projects and Apple Photos." }
        if model.ready(.appSearch) { return "Search is off. Only apps and meetings are selected." }
        return "Choose locations or download the model in Local models to search apps and meetings only."
    }

    private var modelDetail: String {
        let asset = LocalAsset.appSearch
        let state = model.searchIndexDetail ?? (model.ready(asset) ? "Downloaded" : "Optional download")
        return asset.name + " · " + asset.size + " · " + state
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: Look.Space.x8) {
            HStack {
                Text("Search in").font(Look.groupLabel).accessibilityAddTraits(.isHeader)
                Spacer()
                if files.configured {
                    Button("Search…") { model.showSearch() }.settingsLink()
                    Button("Add folder…") { chooseFolder(files) }.settingsLink()
                    Menu("More") {
                        Button("Exclude subfolder…") { chooseFolder(files, excluding: true) }.disabled(
                            files.folders.isEmpty)
                        Button("Refresh index") { files.refresh() }.disabled(files.paused)
                    }.fixedSize()
                } else {
                    Button("Choose locations…") { setup = true }.settingsLink()
                }
            }
            Hairline()
            locations("Folders", icon: "folder", urls: files.folders.filter { !files.projects.contains($0) })
            locations("Developer projects", icon: "chevron.left.forwardslash.chevron.right", urls: files.projects)
            locations("Excluded folders", icon: "folder.badge.minus", urls: files.exclusions, excluded: true)
            SwitchRow(
                "Apple Photos",
                isOn: Binding(
                    get: { files.includesPhotos }, set: { files.includePhotos($0, keepApps: model.ready(.appSearch)) })
            )
            .labeledContentStyle(RowLabeledContentStyle())
            Hairline()
            if files.invalidFolder {
                Text("Choose a specific local folder. Exclusions must be inside a searchable folder.").settingsNote()
            }
        }
        .disabled(AppDefaults.snapshotting || !AppDefaults.launch.acceptsInput)
        .sheet(isPresented: $setup) { FileSetupSheet(files: files, library: model.library) }
    }

    @ViewBuilder private func locations(_ title: String, icon: String, urls: [URL], excluded: Bool = false) -> some View
    {
        if !urls.isEmpty {
            DisclosureGroup {
                ForEach(urls, id: \.path) { folder in
                    HStack(spacing: Look.Space.x8) {
                        Text((folder.path as NSString).abbreviatingWithTildeInPath)
                            .font(Look.callout).lineLimit(1).truncationMode(.middle).help(folder.path)
                        Spacer()
                        Button(excluded ? "Include" : "Remove") {
                            files.remove(folder, keepApps: model.ready(.appSearch))
                        }
                        .settingsLink().accessibilityLabel(
                            (excluded ? "Include " : "Remove ") + folder.lastPathComponent)
                    }
                }
            } label: {
                HStack(spacing: Look.Space.x8) {
                    Label(title, systemImage: icon).font(Look.rowTitle)
                    Spacer(minLength: 0)
                    Text("\(urls.count)").font(Look.callout).monospacedDigit().foregroundStyle(Look.windowHint)
                }
                .frame(maxWidth: .infinity)
            }
            Hairline()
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
