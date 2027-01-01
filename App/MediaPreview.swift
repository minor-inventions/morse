import AVKit
import MorseSearch
import SwiftUI

/// Plays a recording that matched, from where it matched.
struct MediaPreview: View {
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
