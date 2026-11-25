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

    private var setup: Setup {
        #if DEBUG
            if let shown = model.snapshotSetup { return shown }
        #endif
        let landed = model.recent.entries.first?.id != before && !tried.isEmpty
        return Setup(mic: mic, accessibility: accessibility, landed: landed)
    }

    var body: some View {
        // Uneven columns, 7 to 5: the permissions lead, the try-it page sits beside them.
        GeometryReader { space in
            let columns = min(space.size.width - 2 * Look.pageInset, Look.setupWidth) - 32
            HStack(alignment: .top, spacing: 32) {
                permissions.frame(width: columns * 7 / 12, alignment: .leading)
                tryIt.frame(width: columns * 5 / 12)
            }
            .padding(.horizontal, Look.pageInset)
            .padding(.bottom, Look.pageInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Look.paper)
        .foregroundStyle(Look.ink)
        .toolbar(removing: .title)
        .toolbarBackground(.hidden, for: .windowToolbar)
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

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 0) {
            PenMark()
                .fill(Look.ink)
                .frame(width: 64, height: 22)
                .accessibilityLabel("Morse")
                .padding(.top, Look.pageTop)
            Text(setup.heading)
                .font(Look.display)
                .tracking(Look.displayTracking)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 24)
            VStack(alignment: .leading, spacing: 24) {
                Line(
                    name: "Microphone",
                    sentence: setup.mic == .denied
                        ? "Morse is turned off in System Settings. Turn it on, and it listens only when you hold or tap the key."
                        : "Morse listens only when you hold or tap the key. Nothing is kept.",
                    done: setup.micDone
                ) {
                    if setup.mic == .denied {
                        SetupButton("Open System Settings", primary: true, action: model.openMicSettings)
                    } else {
                        SetupButton("Allow", primary: true) { Task { await model.askForMic() } }
                    }
                }
                Line(
                    name: "Accessibility", sentence: "So your words land in the app you’re using.",
                    done: setup.accessibilityDone
                ) {
                    SetupButton("Open System Settings", primary: setup.micDone, action: model.openAccessibility)
                }
            }
            .padding(.top, 48)
            Spacer(minLength: 24)
            if setup.finished {
                SetupButton("Done", primary: true) {
                    model.setupOpen = false
                    dismissWindow(id: SettingsWindow.id)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private var tryIt: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 8) {
                Text("Your key").foregroundStyle(Look.quiet)
                Spacer(minLength: 0)
                ShortcutField(
                    shortcut: model.keys.separate ? $model.keys.hold : $model.keys.one, monitor: model.keyMonitor,
                    minWidth: nil)
            }
            .font(.system(size: 13))
            TextEditor(text: triedText())
                .font(Look.reading)
                .lineSpacing(Look.readingLeading)
                .scrollContentBackground(.hidden)
                .focused($trying)
                .accessibilityLabel("Try it")
                .overlay(alignment: .topLeading) {
                    if triedText().wrappedValue.isEmpty {
                        Text("Hold \(model.holdKey ?? "your key") and say anything.")
                            .font(Look.reading)
                            .foregroundStyle(Look.quiet)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
        }
        .padding(24)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Look.paper2, in: .rect(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Look.rule, lineWidth: 0.5))
        // Level with the heading's cap height, under the mark.
        .padding(.top, Look.pageTop + 24)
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
    let name: String
    let sentence: String
    let done: Bool
    @ViewBuilder let action: () -> Action

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text(name)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(done ? Look.quiet : Look.ink)
                Text(sentence)
                    .font(.system(size: 13))
                    .lineSpacing(3)
                    .foregroundStyle(Look.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if done {
                    Label("Allowed", systemImage: "checkmark")
                        .font(.system(size: 13))
                        .foregroundStyle(Look.quiet)
                } else {
                    action()
                }
            }
            .padding(.top, 2)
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

/// Morse's one hand-made mark: a dot and a dash, as if drawn with a pen. Drawn in a
/// 64 × 22 box.
struct PenMark: Shape {
    func path(in rect: CGRect) -> Path {
        let x = rect.width / 64
        let y = rect.height / 22
        func p(_ px: CGFloat, _ py: CGFloat) -> CGPoint { CGPoint(x: rect.minX + px * x, y: rect.minY + py * y) }
        var path = Path()
        path.move(to: p(9.5, 6.2))
        path.addCurve(to: p(14.9, 11.1), control1: p(12.6, 5.8), control2: p(15.1, 8.1))
        path.addCurve(to: p(8.9, 16.3), control1: p(14.7, 14.3), control2: p(12.0, 16.6))
        path.addCurve(to: p(4.4, 10.9), control1: p(6.1, 16.0), control2: p(4.1, 13.7))
        path.addCurve(to: p(9.5, 6.2), control1: p(4.7, 8.4), control2: p(6.7, 6.5))
        path.closeSubpath()
        path.move(to: p(22.8, 9.6))
        path.addCurve(to: p(56.5, 8.9), control1: p(29.6, 8.3), control2: p(38.7, 8.0))
        path.addCurve(to: p(60.0, 11.5), control1: p(58.9, 9.0), control2: p(60.1, 10.1))
        path.addCurve(to: p(56.1, 13.9), control1: p(59.9, 13.1), control2: p(58.5, 13.9))
        path.addCurve(to: p(23.7, 15.5), control1: p(43.5, 14.0), control2: p(33.8, 14.5))
        path.addCurve(to: p(20.0, 13.4), control1: p(21.5, 15.7), control2: p(20.1, 14.9))
        path.addCurve(to: p(22.8, 9.6), control1: p(19.9, 11.8), control2: p(20.9, 10.1))
        path.closeSubpath()
        return path
    }
}
