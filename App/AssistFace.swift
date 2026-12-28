import MorseCompanion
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
            case .listening(let heard):
                Strip(lead: .listening, text: heard.isEmpty ? "Listening…" : heard)
            case .working(let step):
                Strip(lead: .working, text: step)
            case .saying(let step, let words):
                Caption(step: step, words: words)
            case .confirming(let label, let remaining):
                Countdown(text: label, remaining: remaining, model: model)
            case .ended(let ending, let text):
                Strip(lead: Strip.Lead(ending), text: text)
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

    var body: some View {
        HStack(spacing: AssistInset.gap) {
            leading
            SpareWidth {
                Text(text)
                    .font(Look.bodyMedium)
                    // What's heard grows at its end: keep the newest words.
                    .truncationMode(lead == .listening ? .head : .tail)
                    // Always one line: the chat has the whole of a failure.
                    .lineLimit(1)
                    .contentTransition(.opacity)
            }
            PillCompanion(expression: expression)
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
            Wave()
        case .working: WorkingDots()
        case .done: PillBadge(badge: .done)
        case .failed: PillBadge(badge: .failed)
        case .stopped: PillBadge(badge: .stopped)
        }
    }

    private var expression: CompanionExpression {
        switch lead {
        case .listening: .listening
        case .working: .thinking
        case .done: .landed
        case .failed, .stopped: .rest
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

/// A point more than one line asks for: between two whole-point neighbours, rounding could take the fraction
/// it needs and cut the last word.
private struct SpareWidth: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews[0].sizeThatFits(proposal)
        return CGSize(width: min(size.width.rounded(.up) + 1, proposal.width ?? .infinity), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// The step, and what Morse said about it underneath.
private struct Caption: View {
    let step: String
    let words: String

    var body: some View {
        HStack(spacing: AssistInset.gap) {
            WorkingDots()
            VStack(alignment: .leading, spacing: Look.Space.x2) {
                Text(step).font(Look.bodyMedium).lineLimit(1)
                Text(words)
                    .font(Look.callout)
                    .foregroundStyle(Look.capsuleInk.opacity(0.72))
                    .lineLimit(1)
            }
            PillCompanion(expression: .thinking)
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
                    .litGlass(AssistInset.button / 2) {
                        Circle().fill(Look.capsuleInk.opacity(0.06))
                            .overlay { Circle().strokeBorder(Look.capsuleInk.opacity(0.25), lineWidth: pixel) }
                    }
                    .contentShape(Circle())
            }
            .fixedSize()
            .accessibilityLabel("Cancel")
            .help("Cancel (Esc)")
            Button(action: model.now) {
                HStack(spacing: Look.Space.x4) {
                    Text(text).lineLimit(1).truncationMode(.middle)
                    if showSeconds { Text("· \(remaining)").fixedSize() }
                }
                .font(Look.bodyMedium, tabular: showSeconds)
                .litInk(.ready, else: Look.capsule)
                .padding(.horizontal, Look.Space.x12)
                .frame(height: AssistInset.button)
                .background {
                    if showSeconds {
                        Color.clear.litGlass(AssistInset.button / 2, .ready) { Capsule().fill(Look.capsuleInk) }
                    } else {
                        CountdownFill(remaining: remaining).id(remaining)
                    }
                }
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
struct CountdownFill: View {
    let remaining: Int
    @State private var tick = ContinuousClock.now
    @Environment(\.lit) private var lit

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { _ in
            let elapsed = tick.duration(to: .now) / .seconds(1)
            let fill = SharedPill.countdownFill(remaining: remaining, elapsed: elapsed)
            if lit != nil {
                LitGlass(corner: AssistInset.button / 2, level: .ready, fill: fill)
            } else {
                Look.capsuleInk
                    .scaleEffect(x: fill, y: 1, anchor: .leading)
                    .background(Look.capsuleInk.opacity(0.58))
                    .background(Look.capsule)
                    .clipShape(Capsule())
            }
        }
        .accessibilityHidden(true)
    }
}

/// Listening: three small bars that rise and fall in turn.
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
    /// Same height for the action and its round cancel button.
    static let button: CGFloat = 28
}
