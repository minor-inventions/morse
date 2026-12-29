import MorseModels
import MorseSpeech
import SwiftUI

struct LocalModelList: View {
    let model: AppModel
    @State private var deleting: LocalAsset?
    @State private var problem: String?
    @State private var setup = false

    private var library: LocalLibrary { model.library }
    private var total: String {
        let bytes = LocalAsset.all.filter(library.ready.contains).reduce(0) { $0 + $1.bytes }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    var body: some View {
        HStack {
            Text("\(total) downloaded").settingsNote()
            Spacer()
            Button("Use local defaults…") { MainWindow.settings.push(.defaults(.onDevice)) }.settingsLink()
        }
        if let problem { Text(problem).settingsNote() }
        if let error = model.speechModels.failure { Text(error).settingsNote() }
        group("Speech to text", "waveform", LocalModelOption.speechOptions(ultraMode: model.speechModels.ultraMode))
        group("Cleanup", "sparkles", LocalModelOption.cleanupOptions)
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
        if library.failure == asset && !model.ready(asset) { return model.detail(for: asset) }
        switch option {
        case .cleanup(.apple): return "Built into macOS"
        case .speech(.tinyASR): return asset.size + " · Lightweight English dictation"
        case .speech(.clean): return asset.size + " · Skips fillers and repeats"
        case .speech(.verbatim): return asset.size + " · Keeps fillers and repeats"
        case .speech(.cohereNano):
            let language = model.speechModels.cohereLanguage
            let description = language == .english ? "Fast speech and code terms" : "Listens for \(language.name)"
            return asset.size + " · " + description
        case .speech(.multilingual), .speech(.ultra):
            let description = model.ready(asset) ? model.speechModels.modeDetail : "English and Multilingual modes"
            return asset.size + " · " + description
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
        } else {
            Button(library.failure == asset ? "Retry" : "Download") {
                library.download(asset)
            }
            .morseButton()
            .disabled(library.active != nil || AppDefaults.snapshotting)
            .accessibilityLabel("Download " + asset.name)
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

extension SpeechModels {
    var modeDetail: String {
        ultraMode == .english ? "Formats numbers & code" : "Works with 25 languages"
    }
}

/// Keep the picker next to the row actions. At narrow widths give it its own trailing line.
struct SpeechOptionRow<Row: View>: View {
    let picker: SpeechOptionPicker?
    @ViewBuilder let row: (SpeechOptionPicker?) -> Row

    var body: some View {
        if let picker {
            ViewThatFits(in: .horizontal) {
                row(picker)
                VStack(alignment: .trailing, spacing: 0) {
                    row(nil)
                    picker.padding(.bottom, Look.Space.x12)
                }
            }
        } else {
            row(nil)
        }
    }
}

/// Parakeet Ultra's mode or Cohere Nano's language, once the model is downloaded.
struct SpeechOptionPicker: View {
    private let models: SpeechModels
    private let asset: LocalAsset

    init?(model: AppModel, asset: LocalAsset?) {
        guard let asset, asset == .speech(.ultra) || asset == .speech(.cohereNano), model.ready(asset) else {
            return nil
        }
        models = model.speechModels
        self.asset = asset
    }

    var body: some View {
        if asset == .speech(.ultra) {
            UltraModePicker(models: models)
        } else {
            SpokenLanguagePicker(models: models)
        }
    }
}

struct SpokenLanguagePicker: View {
    @Bindable var models: SpeechModels

    var body: some View {
        Picker("Cohere Nano language", selection: $models.cohereLanguage) {
            ForEach(SpokenLanguage.allCases) { Text($0.name).tag($0) }
        }
        .pickerStyle(.menu).labelsHidden().fixedSize()
        .disabled(AppDefaults.snapshotting || !AppDefaults.launch.acceptsInput)
    }
}

struct UltraModePicker: View {
    let models: SpeechModels
    @Environment(\.pixelLength) private var pixel
    @Environment(\.layoutDirection) private var direction
    @FocusState private var focus: UltraMode?

    var body: some View {
        HStack(spacing: 0) {
            segment("English", .english)
            segment("Multilingual", .multilingual)
        }
        .padding(Look.Space.x2)
        .background(Look.hover, in: Capsule())
        .overlay { Capsule().strokeBorder(Look.rule, lineWidth: pixel).allowsHitTesting(false) }
        .fixedSize()
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { key in
            let first = (key.key == .leftArrow) == (direction == .leftToRight)
            let mode: UltraMode = first ? .english : .multilingual
            models.setUltraMode(mode)
            focus = mode
            return .handled
        }
        .accessibilityRepresentation {
            Picker(
                "Parakeet Ultra mode", selection: Binding(get: { models.ultraMode }, set: { models.setUltraMode($0) })
            ) {
                Text("English").tag(UltraMode.english)
                Text("Multilingual").tag(UltraMode.multilingual)
            }
            .pickerStyle(.segmented)
        }
        .disabled(models.loading != nil || AppDefaults.snapshotting || !AppDefaults.launch.acceptsInput)
    }

    private func segment(_ title: String, _ mode: UltraMode) -> some View {
        let selected = models.ultraMode == mode
        return Button {
            models.setUltraMode(mode)
        } label: {
            Text(title)
                .font(Look.bodyMedium)
                .foregroundStyle(selected ? Look.paper : Look.windowHint)
                .padding(.horizontal, Look.Space.x12)
                .padding(.vertical, Look.Space.x4)
                .background(selected ? Look.ink : Color.clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focused($focus, equals: mode)
    }
}
