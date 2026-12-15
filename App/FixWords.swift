import MorseCore
import SwiftUI

/// A dictation as words you can click. Click one it got wrong (shift-click another to
/// take in the words between), type how it's written, press Return. Esc goes back to
/// the list. The fix teaches Morse for next time; it doesn't change what was pasted.
struct FixWords: View {
    let text: String
    let model: AppModel
    let done: () -> Void
    @State private var anchor: Int?
    @State private var end: Int?
    @State private var vocabulary: LearnedWords.Vocabulary?
    @State private var said = ""
    @State private var typed = ""
    @State private var failed = false
    @State private var saved: String?
    @FocusState private var wordFocus: Int?
    @FocusState private var field: Field?

    private enum Field { case said, written }

    private var words: [String] { ClickedWords.split(text) }

    private var picked: ClosedRange<Int>? {
        guard let anchor, let end else { return nil }
        return min(anchor, end)...max(anchor, end)
    }

    private var selection: String? {
        guard let anchor, let end else { return nil }
        return ClickedWords.text(words, from: anchor, to: end)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Flow(spacing: 0) {
                ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                    let selected = picked?.contains(index) == true
                    Button {
                        pick(index)
                    } label: {
                        Text(word)
                            .font(Look.reading)
                            .underline(selected)
                            .foregroundStyle(selected ? Look.ink : Look.quiet)
                            .padding(2)
                            .background(
                                RoundedRectangle(cornerRadius: Look.Radius.xs)
                                    .fill(selected ? Look.rule : .clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focused($wordFocus, equals: index)
                    .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
                        guard vocabulary == nil else { return .ignored }
                        let next = index + (press.key == .leftArrow ? -1 : 1)
                        guard words.indices.contains(next) else { return .ignored }
                        if press.modifiers.contains(.shift) {
                            if anchor == nil { anchor = index }
                            end = next
                        } else {
                            anchor = next
                            end = next
                        }
                        wordFocus = next
                        return .handled
                    }
                    .onKeyPress(.return) {
                        if end == index { begin() } else { pick(index) }
                        return .handled
                    }
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .help("Click to fix this word. Shift-click to take in more words.")
                }
            }
            .onAppear { if !words.isEmpty { wordFocus = 0 } }
            if let vocabulary {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    GridRow {
                        Text("You say")
                        TextField("What you say", text: $said).focused($field, equals: .said)
                    }
                    GridRow {
                        Text("Write")
                        TextField("How it's written", text: $typed).focused($field, equals: .written)
                    }
                }
                .textFieldStyle(.roundedBorder)
                .onSubmit(save)
                .onChange(of: said) { failed = false }
                .onChange(of: typed) { failed = false }
                Text(verbatim: hint(vocabulary.fix(heard: said, written: typed, replacing: selection)))
                    .font(.callout)
                    .foregroundStyle(failed ? Look.danger : Look.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let saved {
                Text(saved)
                    .font(.callout)
                    .foregroundStyle(Look.quiet)
            } else {
                Text("Select a word or use Shift and the arrow keys, then press Return.")
                    .font(.callout)
                    .foregroundStyle(Look.quiet)
            }
        }
        .onExitCommand { anchor == nil ? done() : cancel() }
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
            begin()
            typed = pick.typed
        }
    #endif

    private func pick(_ index: Int) {
        if anchor != nil, NSEvent.modifierFlags.contains(.shift) {
            end = index
        } else {
            anchor = index
            end = index
        }
        begin()
    }

    private func begin() {
        guard let selection else { return }
        let current = AppDefaults.learned.vocabulary(words: AppDefaults.words)
        vocabulary = current
        let correction = current.list.correction(for: selection)
        said = correction.said ?? ""
        typed = correction.written
        saved = nil
        failed = false
        field = said.isEmpty ? .said : .written
    }

    private func hint(_ fix: LearnedWords.Fix) -> String {
        if failed { return "Couldn’t confirm that fix. Try again." }
        if said.isEmpty { return "Enter the words you said." }
        if typed.isEmpty { return "Enter how to write it." }
        switch fix {
        case .spelling(let entry): return "“\(entry.said)” → \(entry.written). Return saves. Esc cancels."
        case .overridden(let spelling): return "Your words use “\(spelling)”. Edit it in Dictionary."
        case .unchanged: return "Already spelled this way. Esc cancels."
        case .invalid: return "Use plain spoken words and a single line of text."
        }
    }

    private func save() {
        guard let result = model.learn(heard: said, written: typed, replacing: selection) else {
            failed = true
            return
        }
        guard case .spelling(let entry) = result else {
            vocabulary = AppDefaults.learned.vocabulary(words: AppDefaults.words)
            failed = false
            return
        }
        saved = "Saved “\(entry.said)” → \(entry.written)"
        cancel()
    }

    private func cancel() {
        wordFocus = end
        anchor = nil
        end = nil
        vocabulary = nil
        said = ""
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
            let size = subview.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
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
            let size = subview.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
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
