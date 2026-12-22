import MorseCompanion
import MorseDesign
import SwiftUI

struct CommandView: View {
    @Bindable var session: Session
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var scheme
    @FocusState private var typing: Bool
    @State private var composing = false

    private var ink: Color { MorsePalette.ink(scheme) }
    private var paper: Color { MorsePalette.paper(scheme) }
    private var empty: Bool { session.history.isEmpty && session.current == nil }

    var body: some View {
        VStack(spacing: 0) {
            header
            if empty {
                Text("Try “Add milk to my reminders” or “Set an alarm for 7”")
                    .font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { typing = false }
            } else {
                transcript
            }
            dock
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
        .sheet(isPresented: $session.showingAccount) { AccountView(session: session, chat: session.chat) }
        .sheet(isPresented: $session.showingSetup) { SetupView(setup: session.setup) }
        .task(id: scenePhase) { if scenePhase == .active { await session.setup.check() } }
        .foregroundStyle(ink)
        .background(paper.ignoresSafeArea())
        .animation(.snappy(duration: 0.25), value: session.phase)
        .animation(.snappy(duration: 0.25), value: composing)
        .onChange(of: session.phase) { _, _ in
            if !session.waiting { (typing, composing) = (false, false) }
        }
        .onChange(of: typing) { _, value in
            if !value, session.text.isEmpty { composing = false }
        }
        .onChange(of: scenePhase) { _, value in
            if value == .background, session.asking || session.preparing {
                session.stop()
            } else if value == .background || (value == .inactive && session.phase != .requesting) {
                session.cancel()
            }
        }
    }

    private var header: some View {
        CompanionHeader(session: session)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .trailing) {
                Button {
                    typing = false
                    session.showingAccount = true
                } label: {
                    Image(systemName: "person.crop.circle").font(.title2).foregroundStyle(.secondary)
                        .frame(width: 44, height: 44, alignment: .trailing)
                }
                .buttonStyle(.plain)
                .disabled(session.phase != .ready)
                .accessibilityLabel("Account")
            }
            .padding(.vertical, 12)
    }

    private var transcript: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                ForEach(session.history) { ExchangeView(exchange: $0) }
                if let current = session.current {
                    ExchangeView(exchange: current, step: session.step, asking: session.asking)
                }
            }
            .padding(.vertical, 16)
        }
        .defaultScrollAnchor(.bottom)
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    @ViewBuilder private var dock: some View {
        VStack(spacing: 14) {
            if !session.notice.isEmpty {
                Text(session.notice).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            if session.phase == .ready, !session.chat.connected {
                Button(session.chat.signedIn ? "Check ChatGPT" : "Connect ChatGPT") { session.showingAccount = true }
                    .buttonStyle(.bordered).controlSize(.large).tint(ink)
            }
            if session.phase == .ready, session.setup.needed {
                Button("Set up iPhone control") { session.showingSetup = true }
                    .buttonStyle(.bordered).controlSize(.large).tint(ink)
            }
            switch session.phase {
            case .confirming:
                HStack(spacing: 12) {
                    Button {
                        session.reply(nil)
                    } label: {
                        Text("Stop").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered).tint(ink)
                    Button {
                        session.reply("")
                    } label: {
                        Text("Continue").foregroundStyle(paper).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).tint(ink)
                }
                .font(.headline).controlSize(.extraLarge)
            case .asking, .working:
                round("stop.fill", "Stop", fill: ink) { session.stop() }
            case .ready, .answering:
                if composing { field } else { microphone }
            case .requesting, .listening, .finishing:
                Text(session.text.isEmpty ? "Listening…" : session.text)
                    .font(.title3.weight(.medium)).multilineTextAlignment(.center)
                    .foregroundStyle(session.text.isEmpty ? .secondary : .primary)
                ZStack {
                    round("checkmark", "Finish command", fill: .red) { session.finish() }
                        .disabled(session.phase != .listening)
                        .opacity(session.phase == .listening ? 1 : 0.5)
                    side("xmark", "Cancel") { session.cancel() }
                }
            }
            if session.phase == .answering {
                Button("Stop") { session.stop() }.font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
    }

    private var microphone: some View {
        ZStack {
            round("waveform", session.phase == .answering ? "Answer" : "Talk to Morse", fill: ink) {
                Task { try? await session.listen() }
            }
            side("keyboard", "Type instead") {
                composing = true
                typing = true
            }
        }
    }

    private func round(_ image: String, _ label: String, fill: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: image).font(.system(size: 30, weight: .medium)).foregroundStyle(paper)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 84, height: 84)
                .background(fill, in: Circle())
                .padding(6)
                .background(Circle().stroke(ink.opacity(0.14)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func side(_ image: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: image).font(.system(size: 20, weight: .medium))
                .frame(width: 52, height: 52)
                .background(ink.opacity(0.065), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var field: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(session.phase == .answering ? "Answer" : "Ask Morse", text: $session.text, axis: .vertical)
                .accessibilityLabel("Command")
                .focused($typing)
                .lineLimit(1...5)
                .padding(.vertical, 11)
                .onChange(of: session.text) { session.edit() }
            let blank = session.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            Button {
                if blank { Task { try? await session.listen() } } else { session.run() }
            } label: {
                Image(systemName: blank ? "waveform" : "arrow.up").font(.system(size: 17, weight: .bold))
                    .foregroundStyle(paper).contentTransition(.symbolEffect(.replace))
                    .frame(width: 36, height: 36)
                    .background(ink, in: Circle())
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(blank ? "Talk to Morse" : "Run command")
        }
        .buttonStyle(.plain)
        .padding(.leading, 20).padding(.trailing, 4)
        .background(ink.opacity(0.065), in: RoundedRectangle(cornerRadius: 24))
    }
}

/// What was asked on the right, and what Morse did or said on the left.
private struct ExchangeView: View {
    let exchange: Exchange
    var step = ""
    var asking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            said(exchange.request)
            ForEach(Array(exchange.asides.enumerated()), id: \.offset) { _, aside in
                Text(aside.question).frame(maxWidth: .infinity, alignment: .leading)
                said(aside.answer)
            }
            if !exchange.reply.isEmpty {
                Text(exchange.reply)
                    .textSelection(.enabled)
                    .accessibilityLabel("Result, \(exchange.reply)")
            } else if asking {
                Text(step).font(.title3.weight(.semibold)).accessibilityLabel("Morse asks, \(step)")
            } else {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(step).foregroundStyle(.secondary).contentTransition(.opacity)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func said(_ words: String) -> some View {
        Text(words)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 20))
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, 48)
    }
}

private struct CompanionHeader: View {
    let session: Session
    private var phase: Session.Phase { session.phase }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var greeting = 0

    private var expression: CompanionExpression {
        switch phase {
        case .requesting, .listening: .listening
        case .finishing: .processing
        case .asking: .thinking
        case .working, .confirming, .answering: .working
        case .ready: .rest
        }
    }

    private func title(_ beat: CompanionBeat) -> some View {
        MorseWordmark {
            MorseMark(expression: expression, beat: beat, levels: phase == .listening ? session.levels : nil)
                .accessibilityHidden(true)
        }
    }

    var body: some View {
        if reduceMotion {
            title(CompanionBeat())
        } else {
            Button {
                greeting += 1
            } label: {
                KeyframeAnimator(initialValue: CompanionBeat(), trigger: greeting) { beat in
                    title(beat)
                } keyframes: { _ in
                    CompanionBeat.greeting()
                }
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.vertical, -9)
            .accessibilityLabel("Say hello to Morse")
            .task {
                do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
                if phase == .ready { greeting += 1 }
            }
        }
    }
}
