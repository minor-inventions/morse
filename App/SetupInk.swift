import MorseDictation
import MorseShell
import MorseSpeech
import SwiftUI

struct SetupLandscape: View {
    @Environment(\.colorScheme) private var scheme
    var violet = false

    var body: some View {
        let dark = scheme == .dark
        let tint = violet ? Look.SetupStyle.iris : Look.SetupStyle.pine
        let base = violet ? Look.SetupStyle.lavender : Look.SetupStyle.mint
        Canvas { context, size in
            for layer in 0..<3 {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                for i in 0...240 {
                    let u = Double(i) / 240
                    let x = u * 10 + Double(layer) * 7
                    let ridge =
                        sin(x * 1.6) * 0.042 + cos(x * 3.2) * 0.018
                        + sin(x * 9) * 0.008 + cos(x * 31) * 0.003
                    let y = 0.81 + Double(layer) * 0.075 + 0.14 * sin(u * .pi) + ridge
                    path.addLine(to: CGPoint(x: u * size.width, y: y * size.height))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.closeSubpath()
                context.fill(path, with: .color(tint.opacity(dark ? 0.09 : 0.055)))
            }
        }
        .background(dark ? tint.opacity(0.19) : base).background(Look.setupPaper)
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct SetupCapsule: ButtonStyle {
    var secondary = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Look.setupButton)
            .padding(.horizontal, Look.SetupStyle.actionInset).frame(
                minWidth: Look.SetupStyle.actionWidth, minHeight: Look.SetupStyle.actionHeight
            )
            .foregroundStyle(secondary ? Look.ink : Look.paper)
            .background(secondary ? Look.ink.opacity(0.08) : Look.ink, in: Capsule())
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed && !reduced ? 0.965 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(reduced ? nil : .easeOut(duration: 0.13), value: configuration.isPressed)
    }
}

extension SetupView {
    var inkPage: Bool { page == .practice || (page == .draft && choice == nil) }

    func ink(_ size: CGSize) -> some View {
        let done = page == .draft
        let busy = listening || model.phase == .working
        let compact = size.height < 570
        return ScrollView {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Button {
                        go(done ? .practice : .welcome, backwards: true)
                    } label: {
                        Image(systemName: "chevron.left").frame(width: 28, height: 32)
                    }
                    .accessibilityLabel("Back").keyboardShortcut("[", modifiers: .command).disabled(busy)
                    Text("Dictation")
                    ForEach(0..<4) { index in
                        Capsule().fill(Look.ink.opacity(index == 2 ? 1 : index < 2 ? 0.42 : 0.18))
                            .frame(width: index == 2 ? 16 : 6, height: 6)
                    }.accessibilityHidden(true)
                    Spacer()
                    Button("Skip") { go(.finish) }.disabled(busy)
                }.buttonStyle(.plain).font(Look.readingMedium).foregroundStyle(Look.windowHint)
                    .padding(.leading, Look.windowButtonsWidth + Look.SetupStyle.contentGap).padding(
                        .trailing, Look.SetupStyle.paperInset
                    ).frame(height: 56)
                heading(done ? "Your first dictation" : "Try dictation", compact)
                    .padding(.top, compact ? 4 : 28)
                Group {
                    if done {
                        Color.clear.frame(height: 1)
                    } else if listening {
                        Text(holding || !model.trigger.isHandsFree ? "Release to finish" : "Tap again to finish")
                    } else if model.phase == .working {
                        Text("Writing your words…")
                    } else if let key = model.holdKey ?? tapKey {
                        HStack {
                            Text(model.holdKey == nil ? "Tap" : "Hold")
                            KeyCap(label: key).font(Look.readingMedium)
                        }
                    }
                }.font(Look.setupBody).foregroundStyle(Look.windowHint).frame(height: 36).padding(.top, 12)
                Spacer(minLength: 42)
                paper(done, compact: compact)
                    .padding(.horizontal, Look.SetupStyle.paperInset)
                Spacer(minLength: 28)
                if done {
                    HStack(spacing: 12) {
                        Button("Try again") { go(.practice, backwards: true) }.buttonStyle(
                            SetupCapsule(secondary: true))
                        Button("Continue") { go(.finish) }.buttonStyle(SetupCapsule())
                    }
                } else {
                    recordControl
                }
            }
            .padding(.bottom, compact ? 20 : 32)
            .frame(maxWidth: .infinity, minHeight: size.height)
        }.scrollBounceBehavior(.basedOnSize)
            .background(SetupLandscape())
            .onDisappear { cancelHold() }
            .onChange(of: touching) {
                if !touching { cancelHold() }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { note in
                if note.object as? NSWindow === MainWindow.window { cancelHold() }
            }
    }

    private func paper(_ done: Bool, compact: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Look.SetupStyle.paperRadius)
        return ZStack {
            shape.fill(Look.setupPaper).scaleEffect(0.97).rotationEffect(.degrees(-3))
            shape.fill(Look.sheet).shadow(color: .black.opacity(0.09), radius: 14, y: 8)
                .overlay(shape.strokeBorder(Look.ink.opacity(0.065)))
            if done {
                Text(original).font(.custom("Georgia", size: compact ? 26 : 32))
                    .multilineTextAlignment(.center).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true).padding(Look.SetupStyle.paperInset)
                    .transition(reduced ? .identity : .opacity.combined(with: .offset(y: 5)))
            } else if listening {
                HStack(spacing: 4) {
                    ForEach(Array(model.pill.model.levels.enumerated()), id: \.offset) { _, level in
                        Capsule().fill(Look.success).frame(width: 4, height: reduced ? 18 : 6 + 46 * level)
                    }
                }.accessibilityElement().accessibilityLabel("Listening")
            } else if model.phase == .working {
                ProgressView().controlSize(.small)
            } else if let issue = model.speechModels.failure {
                Text(issue).padding(Look.SetupStyle.sectionGap)
            } else if model.phase == .problem {
                Text(model.status).padding(Look.SetupStyle.sectionGap)
            } else {
                HStack(spacing: 4) {
                    Capsule().fill(Look.success).frame(width: 2, height: 30)
                        .opacity(blink && !reduced ? 0.2 : 1)
                        .task(id: reduced) {
                            guard !reduced else { return }
                            while !Task.isCancelled {
                                do { try await Task.sleep(for: .milliseconds(640)) } catch { return }
                                withAnimation(.easeInOut(duration: 0.3)) { blink.toggle() }
                            }
                        }
                    Text("Your words will appear here").font(.custom("Georgia", size: compact ? 24 : 29))
                        .foregroundStyle(Look.windowHint)
                }
            }
        }.frame(maxWidth: 556, minHeight: compact ? 150 : 212)
            .fixedSize(horizontal: false, vertical: true)
            .overlay(alignment: .top) {
                SetupCompanion(page: page, listening: false, levels: [], small: true)
                    .frame(width: 96, height: 46).rotationEffect(.degrees(done || reduced ? 0 : -6)).offset(y: -23)
            }
    }

    @ViewBuilder private var recordControl: some View {
        if !model.dictationEnabled {
            primary("Turn on dictation") { model.dictationEnabled = true }
        } else if model.speechModels.failure != nil {
            primary("Retry") { Task { await model.speechModels.choose(model.speechModels.chosen) } }
        } else if let download {
            Text(download.message).frame(height: 48)
        } else if model.speechModels.engine == nil && !AppDefaults.snapshotting {
            ProgressView("Preparing speech recognition…").controlSize(.small)
        } else if tapKey == nil && model.holdKey == nil {
            ShortcutField(
                shortcut: model.keys.separate ? $model.keys.hold : $model.keys.one,
                monitor: model.keyMonitor, refuse: model.refusal(for: .dictate))
        } else {
            Text(listening ? "Listening…" : "Hold to talk")
                .font(Look.setupButton).frame(width: Look.SetupStyle.actionWidth, height: Look.SetupStyle.actionHeight)
                .foregroundStyle(Look.paper).background(Look.ink, in: Capsule())
                .contentShape(Capsule()).scaleEffect(holding && !reduced ? 0.965 : 1)
                .animation(reduced ? nil : .easeOut(duration: 0.14), value: holding)
                .gesture(
                    DragGesture(minimumDistance: 0).updating($touching) { _, active, _ in active = true }.onChanged {
                        _ in
                        guard !holding, model.trigger.state == .idle, model.phase != .working,
                            MainWindow.window?.isKeyWindow == true, model.setupDraft === draft, !model.chatOpen
                        else { return }
                        model.handle(.practiceDown)
                        holding = true
                    }.onEnded { _ in
                        if holding { model.handle(.practiceUp) }
                        holding = false
                    }
                )
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(listening ? "Stop dictation" : "Start dictation")
                .accessibilityAction {
                    guard MainWindow.window?.isKeyWindow == true, model.setupDraft === draft, !model.chatOpen else {
                        return
                    }
                    model.handle(.click)
                }
        }
    }

    private func cancelHold() {
        if holding && model.trigger.state == .practiceHold { model.handle(.escape) }
        holding = false
    }
}
