import SwiftUI

/// What you see when you click the mark in the menu bar.
struct StatusView: View {
    let model: AppModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.status)
                .fixedSize(horizontal: false, vertical: true)
            if let last = model.lastText {
                Text(last)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let loading = model.speechModels.loading {
                ModelProgress(loading: loading)
            }
            if let failure = model.speechModels.failure {
                Text(failure)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            Button("Settings…") { SettingsWindow.open(with: openSettings) }
                .keyboardShortcut(",")
            Button("Quit Morse") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
        .padding(16)
        .frame(width: 320, alignment: .leading)
    }
}
