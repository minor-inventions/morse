import MorseCore
import SwiftUI

/// What you see when you click the mark in the menu bar.
struct StatusView: View {
    let model: AppModel
    let updates: Updates
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.status)
                .fixedSize(horizontal: false, vertical: true)
            if let fix = model.currentProblem?.fix {
                Button(fix.label) { model.fixProblem() }
            }
            if let last = model.lastText {
                FixWords(text: last, model: model)
                    .id(last)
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
            Button("Open Morse") { SettingsWindow.open(with: openWindow, at: .home) }
                .keyboardShortcut(",")
            if updates.isAvailable {
                Button("Check for Updates…") { updates.checkNow() }
            }
            Button("Quit Morse") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
        .padding(16)
        .frame(width: 320, alignment: .leading)
    }
}

/// The last dictation as words you can click. Click one it got wrong (shift-click
/// another to take in the words between), type how it's written, press Return.
/// Esc cancels. The fix teaches Morse for next time; it doesn't change what was pasted.
private struct FixWords: View {
    let text: String
    let model: AppModel
    @State private var anchor: Int?
    @State private var end: Int?
    @State private var typed = ""
    @State private var saved: String?
    @FocusState private var typing: Bool

    private var words: [String] { ClickedWords.split(text) }

    private var picked: ClosedRange<Int>? {
        guard let anchor, let end else { return nil }
        return min(anchor, end)...max(anchor, end)
    }

    private var heard: String? {
        guard let anchor, let end else { return nil }
        return ClickedWords.text(words, from: anchor, to: end)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Flow(spacing: 4) {
                ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                    Text(word)
                        .foregroundStyle(picked?.contains(index) == true ? Color.primary : .secondary)
                        .padding(.horizontal, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 3)
                                .fill(picked?.contains(index) == true ? Color.accentColor.opacity(0.25) : .clear)
                        )
                        .contentShape(Rectangle())
                        .onTapGesture { pick(index) }
                        .help("Click to fix this word. Shift-click to take in more words.")
                }
            }
            if let heard {
                TextField("How it's written", text: $typed)
                    .textFieldStyle(.roundedBorder)
                    .focused($typing)
                    .onSubmit { save(heard) }
                    .onExitCommand { cancel() }
                Text("Return saves \u{201C}\(heard)\u{201D} for next time. Esc cancels.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if let saved {
                Text(saved)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Got a word wrong? Click it to fix it for next time.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        #if DEBUG
            .onAppear(perform: pickForSnapshot)
        #endif
    }

    #if DEBUG
        /// Snapshots only: start with the words the snapshot driver picked.
        private func pickForSnapshot() {
            guard let pick = model.snapshotPick else { return }
            model.snapshotPick = nil
            anchor = pick.from
            end = pick.to
            typed = pick.typed
            typing = true
        }
    #endif

    private func pick(_ index: Int) {
        if anchor != nil, NSEvent.modifierFlags.contains(.shift) {
            end = index
        } else {
            anchor = index
            end = index
        }
        typed = heard.map { $0.trimmingCharacters(in: .punctuationCharacters) } ?? ""
        saved = nil
        typing = true
    }

    private func save(_ heard: String) {
        let written = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !written.isEmpty else { return cancel() }
        if model.learn(heard: heard, written: written) {
            saved = "Learned: \u{201C}\(heard)\u{201D} \u{2192} \(written). Your next dictation will use it."
        } else {
            saved = "Couldn't save that fix."
        }
        anchor = nil
        end = nil
    }

    private func cancel() {
        anchor = nil
        end = nil
        typed = ""
    }
}

/// Lays words out left to right, wrapping like text.
private struct Flow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var row: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                y += row + spacing
                x = 0
                row = 0
            }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            row = max(row, size.height)
        }
        return CGSize(width: proposal.width ?? widest, height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var row: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += row + spacing
                x = bounds.minX
                row = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            row = max(row, size.height)
        }
    }
}
