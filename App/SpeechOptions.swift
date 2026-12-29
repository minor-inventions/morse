import MorseSpeech
import SwiftUI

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
    private let option: SpeechModel.Option

    init?(model: AppModel, asset: LocalAsset?) {
        guard let asset, case .speech(let speech) = asset, let option = speech.option, model.ready(asset) else {
            return nil
        }
        models = model.speechModels
        self.option = option
    }

    var body: some View {
        switch option {
        case .mode: UltraModePicker(models: models)
        case .language: SpokenLanguagePicker(models: models)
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
