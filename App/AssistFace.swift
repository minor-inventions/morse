import MorseCore
import MorseShell
import SwiftUI

/// The assistant's faces in the pill dictation uses: one line while it listens, works or
/// ends; the step with what it said under it; the countdown and its cancel button. Always on the
/// dark capsule, so they're drawn dark whatever the Mac's appearance.
struct AssistFace: View {
    let assist: Pill.Assist
    let model: PillPanel.Model

    var body: some View {
        Group {
            switch assist {
            case .live(let started, let step):
                HStack(spacing: Look.Space.x8) {
                    Wave()
                    if let started {
                        Text("Live · Mic & screen").fixedSize()
                        Text(started, style: .timer).monospacedDigit().fixedSize()
                    } else {
                        Text("Connecting to Live…")
                    }
                    if let step { Text(step).lineLimit(1).truncationMode(.tail) }
                    endLive
                }
                .font(Look.bodyMedium)
                .padding(.horizontal, Look.Space.x12)
                .padding(.vertical, Look.Space.x6)
            case .listening(let heard):
                Strip(lead: .listening, text: heard.isEmpty ? "Listening…" : heard)
            case .working(let step):
                Strip(lead: .working, text: step)
            case .saying(let step, let words, let speaking):
                Caption(step: step, words: words, speaking: speaking)
            case .confirming(let label, let remaining, let live):
                HStack(spacing: Look.Space.x4) {
                    if live { Text("Live · Mic & screen").font(Look.bodyMedium).fixedSize() }
                    Countdown(text: label, remaining: remaining, model: model, live: live)
                    if live { endLive }
                }
                .padding(.horizontal, live ? Look.Space.x8 : 0)
            case .ended(let ending, let text, let speaking):
                Strip(lead: Strip.Lead(ending), text: text, speaking: speaking)
                    // Clicked, it opens the chat, where the request and its reply are kept.
                    .contentShape(Capsule())
                    .onTapGesture(perform: model.click)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Opens the chat")
            }
        }
        .foregroundStyle(Look.capsuleInk)
        .environment(\.colorScheme, .dark)
    }

    private var endLive: some View {
        Button(action: model.endLive) {
            Image(systemName: "stop.circle.fill").imageScale(.large)
                .padding(Look.Space.x4).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("End Live")
        .help("End Live and stop sharing")
    }
}

/// One line: what's heard, the step under way, or how it ended.
private struct Strip: View {
    enum Lead {
        case listening, working, done, failed, stopped

        init(_ ending: Pill.Assist.Ending) {
            switch ending {
            case .done: self = .done
            case .failed: self = .failed
            case .stopped: self = .stopped
            }
        }
    }

    let lead: Lead
    let text: String
    var speaking = false

    var body: some View {
        HStack(spacing: AssistInset.gap) {
            leading
            Text(text)
                .font(Look.bodyMedium)
                // What's heard grows at its end: keep the newest words.
                .truncationMode(lead == .listening ? .head : .tail)
                // Always one line: the chat has the whole of a failure.
                .lineLimit(1)
                .contentTransition(.opacity)
            if speaking { Wave() }
        }
        .padding(.horizontal, AssistInset.text)
        .padding(.vertical, Look.Space.x8)
        .frame(minHeight: 34)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    @ViewBuilder private var leading: some View {
        switch lead {
        case .listening:
            HStack(spacing: Look.Space.x4) {
                Wave()
                PillCompanion(expression: .listening)
            }
        case .working: PillCompanion(expression: .thinking)
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(Look.success)
        case .failed: Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Look.danger)
        case .stopped: Image(systemName: "stop.circle.fill").foregroundStyle(Look.capsuleInk.opacity(0.7))
        }
    }

    private var label: String {
        switch lead {
        case .listening: "Morse is listening: \(text)"
        case .working: "Morse is working: \(text)"
        case .done, .failed, .stopped: text
        }
    }
}

/// The step, and what Morse said about it underneath.
private struct Caption: View {
    let step: String
    let words: String
    let speaking: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x2) {
            HStack(spacing: AssistInset.gap) {
                PillCompanion(expression: speaking ? .speaking : .thinking)
                Text(step).font(Look.bodyMedium).lineLimit(1)
                if speaking { Wave() }
            }
            Text(words)
                .font(Look.callout)
                .foregroundStyle(Look.capsuleInk.opacity(0.72))
                .lineLimit(1)
                .padding(.leading, AssistInset.underHead)
        }
        .padding(.horizontal, AssistInset.text)
        .padding(.vertical, Look.Space.x8)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(step). Morse says: \(words)")
    }
}

/// The session owns the deadline. Pressing the filling button takes the step early.
struct Countdown: View {
    let text: String
    let remaining: Int
    let model: PillPanel.Model
    var inChat = false
    var live = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.pixelLength) private var pixel
    @State private var settled = false

    var body: some View {
        let showSeconds = model.reduceOverride ?? reduceMotion
        HStack(spacing: Look.Space.x6) {
            Button(action: model.cancel) {
                Image(systemName: "xmark")
                    .font(Look.label)
                    .foregroundStyle(Look.capsuleInk)
                    .frame(width: AssistInset.button, height: AssistInset.button)
                    .background(Look.capsuleInk.opacity(0.06), in: Circle())
                    .overlay { Circle().strokeBorder(Look.capsuleInk.opacity(0.25), lineWidth: pixel) }
                    .contentShape(Circle())
            }
            .fixedSize()
            .accessibilityLabel("Cancel")
            .help(live ? "Cancel action" : "Cancel (Esc)")
            Button(action: model.now) {
                HStack(spacing: Look.Space.x4) {
                    Text(text).lineLimit(1).truncationMode(.middle)
                    if showSeconds { Text("· \(remaining)").fixedSize() }
                }
                .font(Look.bodyMedium, tabular: showSeconds)
                .foregroundStyle(Look.capsule)
                .padding(.horizontal, Look.Space.x12)
                .frame(height: AssistInset.button)
                .background {
                    if showSeconds {
                        Look.capsuleInk
                    } else {
                        CountdownFill(remaining: remaining).id(remaining)
                    }
                }
                .clipShape(Capsule())
                .contentShape(Capsule())
            }
            .accessibilityLabel(text)
            .accessibilityValue(remaining == 1 ? "1 second left" : "\(remaining) seconds left")
            .accessibilityHint("Act now")
            #if DEBUG
                .onChange(of: Pill.Assist.confirming(label: text, remaining: remaining), initial: true) { _, action in
                    if inChat && AppDefaults.snapshotting { Countdown.snapshotAction = action }
                }
            #endif
            // Measure once when the action appears. Later pointer moves and ticks don't rearm it.
            .disabled(!settled)
            .background {
                GeometryReader { button in
                    Color.clear.task {
                        let (pointer, height) = model.pointerInWindow()
                        let delay = SharedPill.countdownDelay(
                            inChat: inChat, replacingTyping: model.replacingTyping, action: button.frame(in: .global),
                            pointer: pointer, panelHeight: height)
                        if delay > .zero {
                            do { try await Task.sleep(for: delay) } catch { return }
                        }
                        settled = true
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, inChat ? 0 : Look.Space.x6)
        .frame(minHeight: inChat ? nil : 40)
        .accessibilityElement(children: .contain)
    }
}

/// Each whole-second tick starts a fresh segment, leaving both buttons in place.
private struct CountdownFill: View {
    let remaining: Int
    @State private var tick = ContinuousClock.now

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { _ in
            let elapsed = tick.duration(to: .now) / .seconds(1)
            let fill = SharedPill.countdownFill(remaining: remaining, elapsed: elapsed)
            Look.capsuleInk
                .scaleEffect(x: fill, y: 1, anchor: .leading)
                .background(Look.capsuleInk.opacity(0.58))
                .background(Look.capsule)
        }
        .accessibilityHidden(true)
    }
}

/// Listening or speaking: three small bars that rise and fall in turn.
private struct Wave: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: Look.Space.x2) {
                ForEach(0..<3, id: \.self) { bar in
                    let height = reduceMotion ? 6 : 5.5 + 2.5 * cos(t * 2 * .pi / 0.6 - Double(bar) * 1.6)
                    Capsule().fill(Look.capsuleInk).frame(width: 2, height: height)
                }
            }
            .frame(height: 10)
        }
        .accessibilityHidden(true)
    }
}

/// The assistant's insets, tuned with the pill's (docs/design/pill-motion.md).
private enum AssistInset {
    /// Words inside the capsule, as in the dictation faces.
    static let text: CGFloat = 14
    /// Between the lead mark and the words.
    static let gap: CGFloat = 9
    /// The caption lines up with the step's words: the head and its gap.
    static let underHead: CGFloat = 14.5 + gap
    /// Same height for the action and its round cancel button.
    static let button: CGFloat = 28
}
