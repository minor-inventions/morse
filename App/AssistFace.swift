import MorseCore
import SwiftUI

/// The assistant's faces in the pill dictation uses: one line while it listens, works or
/// ends; the step with what it said under it; the countdown with Cancel and Now. Always on the
/// dark capsule, so they're drawn dark whatever the Mac's appearance.
struct AssistFace: View {
    let assist: Pill.Assist
    let model: PillPanel.Model

    var body: some View {
        Group {
            switch assist {
            case .listening(let heard):
                Strip(lead: .listening, text: heard.isEmpty ? "Listening…" : heard)
            case .working(let step):
                Strip(lead: .working, text: step)
            case .saying(let step, let words, let speaking):
                Caption(step: step, words: words, speaking: speaking)
            case .confirming(let target, let remaining, let action):
                Countdown(
                    text: Pill.Assist.countdown(target: target, remaining: remaining, action: action), model: model)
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
        case .listening: Wave()
        case .working: Beat()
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
                Beat()
                Text(step).font(Look.bodyMedium).lineLimit(1)
                if speaking { Wave() }
            }
            Text(words)
                .font(Look.callout)
                .foregroundStyle(Look.capsuleInk.opacity(0.72))
                .lineLimit(1)
                .padding(.leading, AssistInset.underBeat)
        }
        .padding(.horizontal, AssistInset.text)
        .padding(.vertical, Look.Space.x8)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(step). Morse says: \(words)")
    }
}

/// The seconds before a step that could send, delete or pay. The same countdown shows at
/// what it acts on.
struct Countdown: View {
    let text: String
    let model: PillPanel.Model
    var inChat = false
    @State private var settled = false

    var body: some View {
        HStack(spacing: AssistInset.countdownGap) {
            Text(text)
                .font(Look.bodyMedium, tabular: true)
                .lineLimit(inChat ? 2 : 1)
                .truncationMode(.middle)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Look.Space.x6) {
                Button("Cancel", action: model.cancel).buttonStyle(PillButton(prominent: false))
                Button("Now", action: model.now)
                    .buttonStyle(PillButton(prominent: true))
                    // A click already aimed at a draft must not confirm the action that
                    // replaced it. Cancel, Esc and the countdown itself never wait.
                    .disabled(inChat && model.replacingTyping && !settled)
                    .task {
                        guard inChat, model.replacingTyping else { return }
                        do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                        settled = true
                    }
            }
            .fixedSize()
        }
        .padding(.leading, inChat ? 0 : AssistInset.text)
        .padding(.trailing, inChat ? 0 : Look.Space.x6)
        .frame(minHeight: inChat ? nil : 40)
        .foregroundStyle(Look.capsuleInk)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(text)
        .accessibilityHint("Esc also cancels")
    }
}

private struct PillButton: ButtonStyle {
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Look.label)
            .foregroundStyle(prominent ? Look.capsule : Look.capsuleInk)
            .padding(.horizontal, AssistInset.button)
            .frame(height: 26)
            .background(
                prominent ? AnyShapeStyle(Look.capsuleInk) : AnyShapeStyle(Color.white.opacity(0.14)),
                in: Capsule()
            )
            .contentShape(Capsule())
            .brightness(configuration.isPressed ? -0.08 : 0)
    }
}

/// Working: a white dot that beats once a second.
private struct Beat: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Circle()
                .fill(Look.capsuleInk)
                .frame(width: Look.Space.x8, height: Look.Space.x8)
                .opacity(reduceMotion ? 1 : 0.675 + 0.325 * cos(t * 2 * .pi))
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
    /// The caption lines up with the step's words: the beat and its gap.
    static let underBeat: CGFloat = 17
    /// Between the countdown and its buttons, and inside a button.
    static let countdownGap: CGFloat = 10
    static let button: CGFloat = 10
}
