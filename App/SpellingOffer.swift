import MorseDictation
import SwiftUI

/// Explicit consent before a one-off spoken replacement changes future takes.
struct SpellingOffer: View {
    let model: AppModel
    let fix: FollowUp.Spelling
    @State private var message: String?

    var body: some View {
        HStack(spacing: Look.Space.x8) {
            VStack(alignment: .leading, spacing: Look.Space.x4) {
                Text(message ?? "Remember this spelling?")
                    .font(Look.bodyMedium)
                Text(verbatim: "“\(fix.heard)” → “\(fix.written)”")
                    .font(Look.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if message == nil {
                Button("Save") {
                    switch model.learn(heard: fix.heard, written: fix.written, replacing: fix.heard) {
                    case .spelling: message = "Saved in Dictionary"
                    case .overridden: message = "Edit this spelling in Dictionary"
                    case .unchanged: message = "Already in Dictionary"
                    case .invalid, nil: message = "Couldn’t save this spelling"
                    }
                }
            }
            Button {
                model.suggestedSpelling = nil
            } label: {
                Image(systemName: "xmark").accessibilityLabel("Dismiss spelling suggestion")
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Look.Row.inset)
        .padding(.vertical, Look.Space.x6)
    }
}

#if DEBUG
    import MorseShell

    extension SnapshotDriver {
        func snapshotSpelling(into folder: URL) -> Bool {
            guard ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_SPELLING"] != nil else { return false }
            var recent = RecentDictations()
            recent.add("Ask Sarah about the release.", app: "Notes")
            model.showForSnapshot(recent: recent)
            model.suggestedSpelling =
                FollowUp.correction(
                    previous: "Ask Sara about the release.", spoken: "Morse, replace Sara with Sarah.")?.spelling
            let view = StatusView(model: model, updates: Updates()).background(.background)
            let host = NSHostingView(rootView: view)
            host.setFrameSize(host.fittingSize)
            host.layoutSubtreeIfNeeded()
            if let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let data = bitmap.representation(using: .png, properties: [:])
                try? data?.write(to: folder.appendingPathComponent("spelling.png"))
            }
            return true
        }
    }
#endif
