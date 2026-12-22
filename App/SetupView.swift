import MorseCore
import MorseDictation
import MorseModels
import MorseShell
import MorseSpeech
import SwiftUI

struct SetupView: View {
    @Bindable var model: AppModel
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.accessibilityReduceMotion) var reduced
    @Namespace var geometry
    @State private var step = Setup.Page.welcome
    @State private var mic = Setup.Mic.notAsked
    @State private var accessibility = false
    enum Access { case initial, waiting, resumed }
    @State private var access = Access.initial

    private var accessStep: Access {
        #if DEBUG
            if let snapshot = model.snapshotAccess { return snapshot }
        #endif
        return access
    }

    @State private var returning = Setup.Page.practice
    @State private var back = false
    @State private var starHovered = false
    @State var draft = SetupDraft()
    @State var choice: ProviderChoice?
    @State var revision = 0
    @State var polished = ""
    @State var comparing = false
    @State var polishing = false
    @State var failure: String?

    var page: Setup.Page {
        #if DEBUG
            if let snapshot = model.snapshotSetup { return snapshot }
        #endif
        return step
    }

    private var download: Pill.Download? {
        #if DEBUG
            if model.snapshotSetup != nil { return model.snapshotDownload }
        #endif
        return model.download
    }

    private var tapKey: String? { model.activeKeys.tapKey?.label }
    var listening: Bool { page == .practice && model.phase == .listening }
    private var grants: Setup { Setup(mic: mic, accessibility: accessibility) }

    var body: some View {
        GeometryReader { window in
            let compact = window.size.width < 780
            let inset: CGFloat = compact ? 24 : 64
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        content(compact)
                            .padding(.vertical, 24)
                            .frame(
                                maxWidth: .infinity,
                                minHeight: max(0, window.size.height - (page == .goodbye ? 48 : 124)),
                                alignment: .center
                            )
                            .id("start")
                    }
                    .onChange(of: page) { proxy.scrollTo("start", anchor: .top) }
                }
                if page != .goodbye {
                    Hairline()
                    footer.frame(minHeight: 70)
                }
            }
            .padding(.top, 46)
            .padding(.horizontal, inset)
            .frame(maxWidth: 1040)
            .frame(maxWidth: .infinity)
        }
        .background(Look.setupPaper)
        .foregroundStyle(Look.ink)
        .toolbar(removing: .title)
        .animation(reduced ? nil : .easeOut(duration: 0.27), value: page)
        .task {
            guard !AppDefaults.snapshotting else { return }
            while !Task.isCancelled {
                mic = model.micAccess
                accessibility = Inserter.isAllowed(prompt: false)
                if model.resumingAccessibility {
                    model.resumingAccessibility = false
                    access = .resumed
                    advance()
                }
                if page == .microphone && grants.micDone || page == .accessibility && accessibility {
                    advance()
                }
                if page == .practice && grants.nextPermission != .example { advance() }
                try? await Task.sleep(for: .milliseconds(450))
            }
        }
        .task(id: polishing) { if polishing { await polish() } }
        .task(id: page) {
            guard page == .goodbye, !AppDefaults.snapshotting else { return }
            do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
            model.highlightDictationPill()
            do { try await Task.sleep(for: .seconds(1.6)) } catch { return }
            dismissWindow(id: MainWindow.id)
        }
        .onChange(of: draft.text) {
            if page == .practice && !draft.text.isEmpty { go(.draft) }
        }
        .onDisappear {
            model.setupDraft = nil; model.setupOpen = false
        }
    }

    private func advance() {
        let next = grants.nextPermission
        go(next == .example && choice != nil ? .practice : next)
    }

    func go(_ next: Setup.Page, backwards: Bool = false) {
        back = backwards
        failure = nil
        comparing = false
        polishing = false
        if next == .practice { draft = SetupDraft(); polished = "" }
        model.setupDraft = next == .practice ? draft : nil
        if next != step, !AppDefaults.snapshotting { model.diagnostics.setupPage(next) }
        step = next
    }

    func providers() {
        returning = page
        go(.providers)
    }

    private func selected(_ selected: ProviderChoice?) {
        choice = selected
        revision = model.providers.credentialRevision
        if returning == .draft || returning == .confirm {
            go(choice == nil ? .finish : .draft)
        } else if returning == .example || returning == .practice {
            go(.practice)
        } else {
            advance()
        }
    }

    private var transition: AnyTransition {
        guard !reduced else { return .identity }
        let shift: CGFloat = back ? -14 : 14
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(y: shift)).animation(.easeOut(duration: 0.2).delay(0.07)),
            removal: .opacity.combined(with: .offset(y: -shift / 2)).animation(.easeOut(duration: 0.1)))
    }

    @ViewBuilder private func content(_ compact: Bool) -> some View {
        switch page {
        case .example, .draft, .result:
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    companion(width: 84)
                    Spacer()
                    if page == .result, let choice {
                        Text("Polished with " + model.providers.label(choice)).font(Look.reading)
                    }
                }
                VStack(alignment: .leading, spacing: 24) { writing(compact) }.id(page).transition(transition)
            }.frame(maxWidth: .infinity, alignment: .leading)
        case .providers:
            let layout =
                compact
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 24)) : AnyLayout(HStackLayout(spacing: 32))
            layout {
                VStack(alignment: .leading, spacing: 16) {
                    companion(width: 84)
                    heading("Where should I polish the text?", compact)
                    note(
                        "Dictation is free on your Mac. Online services receive the text you choose to polish and may charge for it."
                    )
                }.frame(maxWidth: .infinity, alignment: .leading)
                SetupProviders(model: model, select: selected) { selected(nil) }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .goodbye:
            VStack(spacing: 16) {
                Spacer()
                heading(model.pill.atTop ? "I’ll be up here." : "I’ll be down here.", compact)
                Text("Look for Morse at the \(model.pill.atTop ? "top" : "bottom") of your screen.")
                    .font(Look.setupBody).foregroundStyle(Look.windowHint)
                Spacer()
                companion(width: 68)
                Image(systemName: model.pill.atTop ? "arrow.up" : "arrow.down")
                    .font(.title2).foregroundStyle(Look.windowHint).accessibilityHidden(true)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
        default:
            HStack(spacing: compact ? 24 : 32) {
                companion(width: compact ? 120 : 228)
                VStack(alignment: .leading, spacing: 20) {
                    panel(compact)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .id(page).transition(transition)
            }
        }
    }

    private func companion(width: CGFloat) -> some View {
        SetupCompanion(
            page: page, listening: listening, levels: listening ? model.pill.model.levels : [], small: width < 100
        )
        .frame(width: width)
        .matchedGeometryEffect(id: "companion", in: geometry)
    }

    func heading(_ title: String, _ compact: Bool) -> some View {
        Text(title).font(Look.setupTitle(compact)).tracking(-1).fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    func note(_ text: String) -> some View {
        Text(text).font(Look.setupBody).foregroundStyle(Look.windowHint)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 480, alignment: .leading)
    }

    func primary(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Look.setupButton).padding(.horizontal, 24).padding(.vertical, 12)
                .foregroundStyle(Look.paper).background(Look.ink, in: Capsule())
        }.buttonStyle(.plain)
    }

    @ViewBuilder private func panel(_ compact: Bool) -> some View {
        switch page {
        case .welcome:
            heading("Hi, I’m Morse.", compact)
            VStack(alignment: .leading, spacing: 12) {
                note("Speak, and I’ll type where your cursor is. Dictate as much as you like, right on your Mac.")
                Text("Free and open source. No account or subscription.").font(Look.setupButton)
            }.frame(minHeight: 94, alignment: .topLeading)
            primary("Set up dictation", advance)
        case .microphone:
            heading(mic == .denied ? "Your mic is off." : "Let me hear you.", compact)
            if mic == .denied {
                note("In System Settings, open Privacy & Security → Microphone and turn on Morse.").frame(
                    minHeight: 94, alignment: .topLeading)
                primary("Open Microphone", model.openMicSettings)
            } else {
                note("Morse uses the microphone only when you ask it to listen.").frame(
                    minHeight: 94, alignment: .topLeading)
                primary("Allow microphone") { Task { await model.askForMic() } }
            }
        case .accessibility:
            heading("Right at your cursor.", compact)
            let app = AppIdentity.current.name
            let openedAccessibility = accessStep != .initial
            let instruction =
                if accessStep == .resumed {
                    "Still waiting for access. If \(app) is already on, select it, click −, then drag it back and turn it on."
                } else if openedAccessibility {
                    "Waiting for access. If \(app) is already on, reopen it to check again. Setup will continue here."
                } else {
                    "To paste your words, turn on \(app) in Accessibility. If it’s missing, drag the app from the panel into the list."
                }
            note(instruction).frame(minHeight: 94, alignment: .topLeading)
            HStack(spacing: 16) {
                primary(openedAccessibility ? "Back to Accessibility" : "Open Accessibility") {
                    if model.openAccessibility(), access == .initial { access = .waiting }
                }
                if accessStep == .waiting {
                    Button("Reopen \(app)") { model.reopenWhenIdle(resumeSetup: true) }.buttonStyle(.plain)
                }
            }
        case .practice:
            heading(listening ? "I’m listening." : "Your turn.", compact)
            if !model.dictationEnabled {
                primary("Turn on dictation") { model.dictationEnabled = true }
            } else if let issue = model.speechModels.failure {
                note(issue)
                primary("Retry") { Task { await model.speechModels.choose(model.speechModels.chosen) } }
            } else if let key = tapKey ?? model.holdKey {
                if model.phase == .working {
                    note("Writing your words…")
                } else if listening {
                    note(Setup.listening(tap: tapKey, handsFree: model.trigger.isHandsFree))
                    Text("Esc to cancel").font(Look.reading)
                } else if model.phase == .problem {
                    note(model.status)
                } else if download == nil && model.speechModels.engine == nil {
                    note("Preparing speech recognition…")
                } else {
                    note(Setup.tryIt(tap: tapKey, hold: model.holdKey, download: download))
                    note(
                        model.pill.atTop
                            ? "Watch the top of your screen: bars open there and move with your voice."
                            : "Watch the dot at the bottom of your screen turn into bars that move with your voice.")
                }
                let activeKey = listening && !model.trigger.isHandsFree ? model.holdKey ?? key : key
                Text(activeKey).font(Look.pageTitle).padding(12)
                    .modifier(KeySurface(highlighted: listening)).offset(y: listening && !reduced ? 3 : 0)
                    .animation(reduced ? nil : .easeOut(duration: 0.1), value: listening)
            } else {
                note("Choose your dictation shortcut.")
                ShortcutField(
                    shortcut: model.keys.separate ? $model.keys.hold : $model.keys.one, monitor: model.keyMonitor,
                    refuse: model.refusal(for: .dictate))
            }
        case .confirm:
            heading("For future dictations", compact)
            note(disclosure)
            primary("Turn on polishing", save)
            Button("Just this once") { go(.finish) }.buttonStyle(.plain)
            if let failure { note(failure); Button("Choose again", action: providers) }
        case .finish:
            heading("Try it in Notes.", compact)
            note("Click in a note where you want your words to go.")
            VStack(alignment: .leading, spacing: 12) {
                if let tap = tapKey {
                    HStack {
                        KeyCap(label: tap)
                        Text("Tap to talk. Tap again to paste.")
                    }
                }
                if let hold = model.holdKey {
                    HStack {
                        KeyCap(label: hold)
                        Text("Hold to talk. Release to paste.")
                    }
                }
                if tapKey == nil && model.holdKey == nil {
                    Text("Set a dictation shortcut in Settings.")
                }
            }.font(Look.setupBody)
            Text("Polishing is \(model.cleanup.enabled ? "on" : "off"). Menu bar → Settings → Cleanup.").font(
                Look.reading)
            HStack(spacing: 16) {
                primary("Done") { go(.goodbye) }
                Button("Practice again") { go(.practice, backwards: true) }.buttonStyle(.plain)
            }
        default: EmptyView()
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if page == .finish {
                Text("Free and open source.").foregroundStyle(Look.quiet)
                Spacer()
                Link(destination: URL(string: "https://github.com/minor-inventions/morse")!) {  // network-ok: link.
                    HStack(spacing: 6) {
                        Image(systemName: starHovered ? "star.fill" : "star")
                            .foregroundStyle(starHovered ? Look.setupGold : Look.ink)
                            .rotationEffect(.degrees(starHovered && !reduced ? -12 : 0))
                        Text("Star Morse on GitHub ↗")
                    }
                }.buttonStyle(.plain).onHover { starHovered = $0 }
                    .animation(reduced ? nil : .easeOut(duration: 0.16), value: starHovered)
            } else {
                if let download {
                    if case .downloading(let fraction) = download {
                        ProgressView(value: fraction).frame(width: 80)
                    }
                    Text(download.message)
                } else {
                    Text(
                        model.speechModels.engine == nil ? "Preparing speech recognition…" : "Speech recognition ready")
                }
                Spacer()
                if page == .draft && !polishing {
                    Button("Try again") { go(.practice, backwards: true) }.buttonStyle(.plain)
                } else if page == .confirm {
                    Button("Back") { go(.result, backwards: true) }.buttonStyle(.plain)
                } else if [.welcome, .microphone, .accessibility].contains(page) && choice == nil {
                    Button("Set up polishing ›", action: providers).buttonStyle(.plain)
                } else if page == .practice {
                    Button("Choose polishing") { providers() }.buttonStyle(.plain).disabled(
                        listening || model.phase == .working)
                }
            }
        }.font(Look.readingMedium)
    }
}
