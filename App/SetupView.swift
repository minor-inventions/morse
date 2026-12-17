import MorseCore
import MorseInsert
import SwiftUI

/// The first launch: two permissions on the left, and a page to try your key on
/// the right. Each line ticks itself off within a second of being allowed.
struct SetupView: View {
    @Bindable var model: AppModel
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var mic = Setup.Mic.notAsked
    @State private var accessibility = false
    @State private var tried = ""
    /// The newest dictation when setup opened: a newer one means words landed.
    @State private var before: RecentDictations.Entry.ID?
    @FocusState private var trying: Bool
    /// The mark above the heading.
    private static let markHeight: CGFloat = 28

    private var setup: Setup {
        #if DEBUG
            if let shown = model.snapshotSetup { return shown }
        #endif
        let landed = model.recent.entries.first?.id != before && !tried.isEmpty
        return Setup(mic: mic, accessibility: accessibility, landed: landed)
    }

    var body: some View {
        GeometryReader { space in
            let compact = space.size.width < 800
            let inset: CGFloat = compact ? 20 : Look.pageInset
            let gap: CGFloat = compact ? 20 : 32
            let columns = min(space.size.width - 2 * inset, Look.setupWidth) - gap
            // Let the permissions scroll on short windows without moving the insertion point.
            HStack(alignment: .top, spacing: gap) {
                ScrollView {
                    permissions(compact: compact)
                        .padding(.bottom, Look.pageTop)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(width: columns * 7 / 12)
                .padding(.top, Look.windowControlsInset)
                tryIt(compact: compact)
                    .padding(.vertical, Look.pageTop)
                    .frame(width: columns * 5 / 12)
            }
            .padding(.horizontal, inset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Look.surface)
        .foregroundStyle(Look.ink)
        .toolbar(removing: .title)
        .task {
            before = model.recent.entries.first?.id
            trying = true
            while !Task.isCancelled {
                mic = model.micAccess
                accessibility = Inserter.isAllowed(prompt: false)
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .onDisappear { model.setupOpen = false }
    }

    private func permissions(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Mark.idle.view(height: Self.markHeight)
                .foregroundStyle(Look.ink)
                .accessibilityLabel("Morse")

            Text(setup.heading)
                .font(compact ? Look.display : Look.hero)
                .tracking(Look.displayTracking)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, compact ? 8 : 12)
            VStack(alignment: .leading, spacing: compact ? Look.Space.x12 : Look.Space.x20) {
                Hairline()
                Line(
                    compact: compact, symbol: "mic", name: "Microphone",
                    sentence: setup.mic == .denied
                        ? "Microphone access is off in System Settings."
                        : "Morse needs microphone access to hear you dictate.",
                    done: setup.micDone
                ) {
                    if setup.mic == .denied {
                        SetupButton("Open Microphone", primary: true, action: model.openMicSettings)
                    } else {
                        SetupButton("Allow", primary: true) { Task { await model.askForMic() } }
                    }
                }
                Hairline()
                Line(
                    compact: compact, symbol: "accessibility", name: "Accessibility",
                    sentence: "So your words land in the app you’re using.",
                    done: setup.accessibilityDone
                ) {
                    SetupButton("Open Accessibility", primary: setup.micDone, action: { model.openAccessibility() })
                }
            }
            .padding(.top, compact ? 12 : 32)
            if setup.finished {
                SetupButton("Done", primary: true) {
                    model.setupOpen = false
                    dismissWindow(id: MainWindow.id)
                }
                .keyboardShortcut(.defaultAction)
                .padding(.top, 24)
            }
        }
    }

    private func tryIt(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            let layout =
                compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                Text("Your key").font(Look.bodyStrong)
                if !compact { Spacer(minLength: 0) }
                ShortcutField(
                    shortcut: model.keys.separate ? $model.keys.hold : $model.keys.one, monitor: model.keyMonitor,
                    refuse: model.refusal(for: .dictate)
                )
                .disabled(model.shortcutEditorBusy)
            }
            Hairline()
            TextEditor(text: triedText())
                .font(Look.reading)
                .lineSpacing(Look.readingLeading)
                .scrollContentBackground(.hidden)
                .focused($trying)
                .accessibilityLabel("Try it")
                .accessibilityHint(setup.practicePrompt(key: model.holdKey, download: download))
                .padding(.horizontal, -5)  // guard-ok: undoes NSTextView's 5 pt inset
                .overlay(alignment: .topLeading) {
                    if triedText().wrappedValue.isEmpty {
                        Text(setup.practicePrompt(key: model.holdKey, download: download))
                            .font(Look.reading)
                            .foregroundStyle(Look.quiet)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.leading, 5)  // guard-ok: NSTextView's own 5 pt text inset
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
        }
        .padding(compact ? 16 : 24)
        .frame(maxHeight: .infinity, alignment: .top)
        .modifier(EditingSurface(focused: trying))
    }

    /// The speech model downloading or being made ready (`Pill.Download`).
    private var download: Pill.Download? {
        #if DEBUG
            if let shown = model.snapshotDownload { return shown }
        #endif
        return model.download
    }

    private func triedText() -> Binding<String> {
        #if DEBUG
            if let text = model.snapshotTried { return .constant(text) }
        #endif
        return $tried
    }
}

/// One permission: its name, why, and its button, or "Allowed" once it's on.
private struct Line<Action: View>: View {
    let compact: Bool
    let symbol: String
    let name: String
    let sentence: String
    let done: Bool
    @ViewBuilder let action: () -> Action

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol)
                .font(Look.reading)
                .frame(width: 20)
                .foregroundStyle(Look.quiet)
                .accessibilityHidden(true)
            let layout =
                compact
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 16))
            layout {
                VStack(alignment: .leading, spacing: 6) {
                    Text(name).font(Look.section)
                    Text(sentence)
                        .font(Look.body)
                        .lineSpacing(3)
                        .foregroundStyle(Look.quiet)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Group {
                    if done {
                        Label("Allowed", systemImage: "checkmark")
                            .foregroundStyle(Look.quiet)
                    } else {
                        action()
                    }
                }
                .fixedSize()
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// The setup screen's buttons: the one that moves you forward in the accent, the rest
/// the Mac's own.
private struct SetupButton: View {
    let title: String
    let primary: Bool
    let action: () -> Void

    init(_ title: String, primary: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.primary = primary
        self.action = action
    }

    var body: some View {
        if primary {
            Button(title, action: action)
                .buttonStyle(.borderedProminent)
                .tint(Look.accent)
        } else {
            Button(title, action: action)
        }
    }
}
