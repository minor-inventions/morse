import MorseModels
import MorseSpeech
import SwiftUI

struct LocalModelList: View {
    let model: AppModel

    var body: some View {
        Text("Models run on this Mac. Download once, then choose where to use each model.").settingsNote()
        VStack(spacing: 0) {
            ForEach(LocalAsset.all, id: \.self) { asset in
                if asset == .appSearch, model.ready(asset), let index = model.library.appIndex {
                    AppIndexLine(state: index.state, retry: { index.retry() })
                } else if asset != .text(.apple) || LocalTextModel.appleAvailable {
                    ModelLine(title: asset.name, detail: asset.tasks + " · " + model.detail(for: asset)) {
                        if model.ready(asset) {
                            Text("Ready").foregroundStyle(Look.windowHint).font(Look.callout)
                        } else {
                            DownloadControl(model: model, asset: asset)
                        }
                    }
                }
            }
        }
        Button("Use local defaults…") { MainWindow.settings.push(.defaults(.onDevice)) }.settingsLink()
        FileSettings(model: model)
    }
}

struct AppIndexLine: View {
    let state: AppIndex.State
    let retry: () -> Void

    var body: some View {
        let asset = LocalAsset.appSearch
        ModelLine(title: asset.name, detail: asset.tasks + " · " + detail) {
            switch state {
            case .idle, .indexing(nil):
                ProgressView().controlSize(.small).accessibilityLabel("Indexing apps")
            case .indexing(let progress?):
                ProgressView(value: progress)
                    .frame(maxWidth: Look.windowButtonsWidth)
                    .accessibilityLabel("Indexing apps")
                    .accessibilityValue(progress.formatted(.percent))
            case .ready:
                Text("Ready").foregroundStyle(Look.windowHint).font(Look.callout)
            case .failed:
                Button("Retry", action: retry).morseButton()
                    .accessibilityLabel("Retry app indexing")
            }
        }
    }

    private var detail: String {
        switch state {
        case .idle, .indexing: "Indexing apps…"
        case .ready: "Apps indexed"
        case .failed: "Couldn’t index apps"
        }
    }
}

extension AppModel {
    func ready(_ asset: LocalAsset) -> Bool {
        if asset == .text(.apple) { return LocalTextModel.appleAvailable }
        if let speech = speechModels.active, ProviderChoice.speech(speech).asset == asset { return true }
        if let voice = localVoice?.pick, .voice(voice) == asset { return true }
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
    @ViewBuilder let controls: Controls

    var body: some View {
        HStack(spacing: Look.Space.x12) {
            VStack(alignment: .leading, spacing: Look.Space.x4) {
                Text(title).font(Look.rowTitle).textSelection(.enabled)
                if !detail.isEmpty {
                    Text(detail).font(Look.callout).foregroundStyle(Look.windowHint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            controls.layoutPriority(1)
        }
        .padding(.vertical, Look.Space.x8)
        .frame(minHeight: Look.Row.regular + Look.Space.x12)
        Hairline()
    }
}
