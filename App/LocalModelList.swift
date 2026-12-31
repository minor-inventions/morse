import MorseModels
import MorseSpeech
import MorseText
import SwiftUI

extension AppModel {
    var localDownloadSummary: String {
        let bytes = LocalAsset.all.filter(library.ready.contains).reduce(0) { $0 + $1.bytes }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) + " downloaded"
    }

}

struct LocalModelList: View {
    let model: AppModel
    @State private var deleting: LocalAsset?
    @State private var problem: String?
    @State private var setup = false

    private var library: LocalLibrary { model.library }
    var body: some View {
        HStack {
            Text(model.localDownloadSummary).settingsNote()
            Spacer()
            Button("Use local defaults…") { MainWindow.settings.push(.defaults(.onDevice)) }.settingsLink()
        }
        if let problem { Text(problem).settingsNote() }
        if let error = model.speechModels.failure { Text(error).settingsNote() }
        group(SettingsPresentation.label(.speech), "waveform", LocalModelOption.speechOptions)
        group(SettingsPresentation.label(.cleanup), "sparkles", LocalModelOption.cleanupOptions)
        group("Meeting notes and revisions", "note.text", [.gemma])
        group("Search", "magnifyingglass", [.search])
            .id(LocalAsset.appSearch)
            .sheet(isPresented: $setup) { FileSetupSheet(files: model.localFiles, library: library) }
            .confirmationDialog(
                deletionTitle, isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                titleVisibility: .visible, presenting: deleting
            ) { asset in
                Button(deleteAction(asset), role: .destructive) { remove(asset) }
                Button("Cancel", role: .cancel) {}
            } message: { asset in
                Text(deletionDetail(asset))
            }
    }

    private func group(_ title: String, _ icon: String, _ options: [LocalModelOption]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(title, systemImage: icon).font(Look.groupLabel).accessibilityAddTraits(.isHeader)
                .padding(.bottom, Look.Space.x6)
            Hairline()
            ForEach(options, id: \.asset) { option in
                let picker = SpeechOptionPicker(model: model, asset: option.asset)
                ModelLine(title: option.title, detail: detail(option), picker: picker) {
                    controls(option)
                }
            }
        }
    }

    private func detail(_ option: LocalModelOption) -> String {
        let asset = option.asset
        if library.needsRepair(asset) || (library.failure == asset && !model.ready(asset)) {
            return model.detail(for: asset)
        }
        switch option {
        case .cleanup(.apple): return "Built into macOS"
        case .speech(let speech):
            return asset.size + " · " + model.speechModels.summary(of: speech, ready: model.ready(asset))
        case .search:
            return asset.size + " · " + (model.searchIndexDetail ?? "Search by meaning")
        default: return asset.size
        }
    }

    @ViewBuilder private func controls(_ option: LocalModelOption) -> some View {
        let asset = option.asset
        if case .speech(let speech) = option, model.speechModels.loading?.model == speech {
            DownloadControl(model: model, asset: asset)
        } else if !model.ready(asset) {
            DownloadControl(model: model, asset: asset)
            if library.hasDownload(asset) { menu(option) }
        } else {
            HStack(spacing: Look.Space.x12) {
                if option == .search && model.localFiles.enabled {
                    SearchIndexControl(index: library.appIndex)
                } else if option == .search {
                    let resume = model.localFiles.canResume(hasModel: true)
                    Button(resume ? "Turn on search" : "Set up…") {
                        if resume { model.localFiles.setEnabled(true) } else { setup = true }
                    }.morseButton()
                } else if let choice = option.choice {
                    if inUse(choice) {
                        InUseLabel()
                    } else {
                        Button("Use") {
                            problem = model.apply(choice) ? nil : "This model is no longer available."
                        }.morseButton().accessibilityLabel("Use " + option.title)
                    }
                }
                if asset != .text(.apple) {
                    menu(option)
                } else {
                    Color.clear.frame(width: Look.Space.x20, height: Look.Space.x2)
                }
            }
            .disabled(AppDefaults.snapshotting || !AppDefaults.launch.acceptsInput)
        }
    }

    private func inUse(_ choice: ProviderChoice) -> Bool {
        if case .speech(let speech) = choice { return model.speechModels.active == speech }
        return choice == model.current(choice.task)
    }

    private func menu(_ option: LocalModelOption) -> some View {
        let asset = option.asset
        return Menu {
            if asset == .appSearch {
                Button("Search settings…") { MainWindow.settings.push(.search) }
            }
            if let url = asset.source { Link("View on Hugging Face", destination: url) }
            Divider()
            if model.localModelUse.protected.contains(asset) {
                Text(protection(asset))
            } else {
                Button("Delete model…", role: .destructive) {
                    deleting = asset
                }.disabled(library.active != nil || !library.hasDownload(asset))
            }
        } label: {
            Image(systemName: "ellipsis").frame(width: Look.Space.x20, height: Look.Space.x20)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Manage " + option.title)
    }

    private func protection(_ asset: LocalAsset) -> String {
        switch asset {
        default: "Choose another model before deleting this one."
        }
    }

    private var deletionTitle: String {
        guard let asset = deleting else { return "" }
        if asset == .appSearch && model.localFiles.enabled {
            return "Delete EmbeddingGemma 2 and turn off Search this Mac?"
        }
        return "Delete " + asset.name + "?"
    }

    private func deleteAction(_ asset: LocalAsset) -> String {
        if asset == .appSearch && model.localFiles.enabled { return "Delete and turn off" }
        return "Delete model"
    }

    private func deletionDetail(_ asset: LocalAsset) -> String {
        if asset == .speech(.ultra) {
            return "This removes the " + asset.size + " download for both English and Multilingual modes."
        }
        if asset == .appSearch {
            return "Only the " + asset.size
                + " download is removed. Your files, photos, index and selections stay on this Mac."
        }
        return "This removes the " + asset.size + " download. You can download it again later."
    }

    private func remove(_ asset: LocalAsset) {
        problem = nil
        if asset == .appSearch && !model.localFiles.setEnabled(false) {
            problem = "Couldn’t turn off search. The model was kept."
            return
        }
        do {
            try library.remove(asset, inUse: model.localModelUse)
        } catch {
            problem = "Couldn’t delete " + asset.name + ". Check whether it’s in use and try again."
            Task { await library.refresh() }
        }
    }
}

struct InUseLabel: View {
    var body: some View {
        Label("In use", systemImage: "checkmark").foregroundStyle(Look.windowHint).font(Look.callout)
    }
}

struct SearchIndexControl: View {
    let index: AppIndex?

    var body: some View {
        switch index?.state ?? .idle {
        case .idle, .indexing(nil):
            ProgressView().controlSize(.small).accessibilityLabel("Indexing apps")
        case .indexing(let progress?):
            ProgressView(value: progress)
                .frame(maxWidth: Look.windowButtonsWidth)
                .accessibilityLabel("Indexing apps")
                .accessibilityValue(progress.formatted(.percent))
        case .ready: InUseLabel()
        case .failed:
            Button("Retry") { index?.retry() }.morseButton().accessibilityLabel("Retry app indexing")
        }
    }
}

extension AppModel {
    var searchIndexDetail: String? {
        guard localFiles.enabled, ready(.appSearch), let index = library.appIndex else { return nil }
        switch index.state {
        case .idle, .indexing: return "Indexing apps…"
        case .ready: return "Apps indexed"
        case .failed: return "Couldn’t index apps"
        }
    }

    var localModelUse: LocalModelUse {
        LocalModelUse(
            chosen: speechModels.chosen, active: speechModels.active, loading: speechModels.loading?.model,
            cleanup: current(.cleanup))
    }
}

extension AppModel {
    func ready(_ asset: LocalAsset) -> Bool {
        if asset == .text(.apple) { return LocalTextModel.appleAvailable }
        if let speech = speechModels.active, ProviderChoice.speech(speech).asset == asset { return true }
        return library.ready.contains(asset)
    }

    func detail(for asset: LocalAsset) -> String {
        if asset == .text(.apple) { return "Built into macOS" }
        if ready(asset) { return "Downloaded" }
        if library.needsRepair(asset) { return "The model failed verification. Retry to download a verified copy." }
        if library.failure == asset { return "Download failed. Check your connection and free space." }
        return asset.size + " download"
    }
}

extension LocalAsset {
    var size: String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }
}

struct DownloadControl: View {
    let model: AppModel
    let asset: LocalAsset
    private var library: LocalLibrary { model.library }

    var body: some View {
        if let loading = model.speechModels.loading, ProviderChoice.speech(loading.model).asset == asset {
            ProgressView(value: loading.progress).controlSize(.small)
                .frame(maxWidth: Look.windowButtonsWidth).accessibilityLabel("Preparing " + asset.name)
        } else if library.active == asset {
            HStack(spacing: Look.Space.x8) {
                if let progress = library.progress {
                    ProgressView(value: progress)
                        .frame(maxWidth: Look.windowButtonsWidth).accessibilityLabel("Downloading " + asset.name)
                } else {
                    ProgressView().controlSize(.small)
                }
                Button("Cancel") { library.cancel() }.settingsLink()
                    .accessibilityLabel("Cancel " + asset.name + " download")
            }
        } else if asset == .text(.apple) {
            Text("Unavailable").font(Look.callout)
        } else if case .speech(let speech) = asset, model.speechModels.needsLoad(speech) {
            Button("Retry") { Task { await model.speechModels.choose(speech) } }
                .morseButton()
                .disabled(AppDefaults.snapshotting)
                .accessibilityLabel("Retry loading " + asset.name)
        } else {
            let action = library.failure == asset || library.needsRepair(asset) ? "Retry" : "Download"
            Button(action) {
                library.download(asset)
            }
            .morseButton()
            .disabled(library.active != nil || AppDefaults.snapshotting)
            .accessibilityLabel(action + " " + asset.name)
        }
    }
}

struct ModelLine<Controls: View>: View {
    let title: String
    let detail: String
    var picker: SpeechOptionPicker?
    @ViewBuilder let controls: Controls

    var body: some View {
        SpeechOptionRow(picker: picker) { picker in
            HStack(spacing: Look.Space.x12) {
                VStack(alignment: .leading, spacing: Look.Space.x4) {
                    Text(title).font(Look.rowTitle).textSelection(.enabled)
                    if !detail.isEmpty {
                        Text(detail).font(Look.callout).foregroundStyle(Look.windowHint)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                picker
                controls.layoutPriority(1)
            }
            .padding(.vertical, Look.Space.x8)
            .frame(minHeight: Look.Row.regular + Look.Space.x12)
        }
        Hairline()
    }
}
