import SwiftUI

/// What you see when you click the mark in the menu bar.
struct StatusView: View {
    let model: AppModel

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
            Divider()
            Button("Quit Morse") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
        .padding(16)
        .frame(width: 320, alignment: .leading)
    }
}
