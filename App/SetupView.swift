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
    @State private var back = false
    @State private var starHovered = false
    @State var draft = SetupDraft()
    @State var choice: ProviderChoice?
    @State var revision = 0
    @State var polished = ""
    @State var comparing = false
    @State var polishing = false
    @State var holding = false
    @GestureState var touching = false
    @State var blink = false
    @State var failure: String?

    var page: Setup.Page {
        #if DEBUG
            if let snapshot = model.snapshotSetup { return snapshot }
        #endif
        return step
    }

    var download: Pill.Download? {
        #if DEBUG
            if model.snapshotSetup != nil { return model.snapshotDownload }
        #endif
        return model.download
    }

    var tapKey: String? { model.activeKeys.tapKey?.label }
    var listening: Bool { page == .practice && model.phase == .listening }
    private var hasFooter: Bool { page != .goodbye && page != .welcome && page != .macPractice }

    var body: some View {
        GeometryReader { window in
            if let start = model.setupStart {
                SetupStart(model: model, path: start) {
                    model.setupStart = nil
                    model.setupAccess.select(.dictation)
                    model.refreshSetup()
                    if model.setupAccess.missing == nil { go(.practice) }
                }.id(start)
            } else if inkPage {
                ink(window.size)
            } else {
                let compact = window.size.width < 780
                let inset: CGFloat = compact ? 24 : 64
                VStack(spacing: 0) {
                    ScrollViewReader { proxy in
                        ScrollView {
                            content(compact)
                                .padding(.vertical, 24)
                                .frame(
                                    maxWidth: .infinity,
                                    minHeight: max(0, window.size.height - (hasFooter ? 124 : 48)),
                                    alignment: .center
                                )
                                .id("start")
                        }
                        .onChange(of: page) { proxy.scrollTo("start", anchor: .top) }
                    }
                    if hasFooter {
                        Hairline()
                        footer.frame(minHeight: 70)
                    }
                }
                .padding(.top, 46)
                .padding(.horizontal, inset)
                .frame(maxWidth: 1040)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Look.setupPaper)
        .foregroundStyle(Look.ink)
        .toolbar(removing: .title)
        .animation(reduced ? nil : .easeOut(duration: 0.27), value: page)
        .task {
            guard !AppDefaults.snapshotting else { return }
            while !Task.isCancelled {
                if model.setupStart == nil && (page == .practice || page == .macPractice || page == .welcome) {
                    model.refreshSetup()
                    if page == .practice && model.setupAccess.missing != nil { go(.welcome, backwards: true) }
                }
                try? await Task.sleep(for: .milliseconds(450))
            }
        }
        .task(id: model.setupAccess) {
            let access = model.setupAccess
            guard !AppDefaults.snapshotting, model.setupStart == nil, page == .welcome, access.justCompleted else {
                return
            }
            do { try await Task.sleep(for: .milliseconds(850)) } catch { return }
            if page == .welcome && model.setupAccess == access { go(access.nextPermission) }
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
            if model.setupAccess.pending != nil { model.privacyHelper.close() }
            MainWindow.settings.presentingSetup = false
            model.setupDraft = nil; model.setupOpen = false
        }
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
        go(.providers)
    }

    private func selected(_ selected: ProviderChoice?) {
        choice = selected
        revision = model.providers.credentialRevision
        go(choice == nil ? .finish : .draft)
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
        case .welcome:
            SetupPermissions(model: model) {
                model.refreshSetup()
                if model.setupAccess.mode == .computer || model.setupAccess.missing == nil {
                    model.privacyHelper.close()
                    go(model.setupAccess.nextPermission)
                }
            }
            .transition(transition)
        case .macPractice:
            SetupMacPractice(model: model) { go(.welcome, backwards: true) }
                .transition(transition)
        case .draft, .result:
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
        Button(title, action: action).buttonStyle(SetupCapsule())
    }

    @ViewBuilder private func panel(_ compact: Bool) -> some View {
        switch page {
        case .confirm:
            heading("For future dictations", compact)
            note(disclosure)
            primary("Turn on polishing", save)
            Button("Just this once") { go(.finish) }.buttonStyle(.plain)
            if let failure { note(failure); Button("Choose again", action: providers) }
        case .finish:
            heading("Dictation is ready", compact)
            note("Place your cursor where you want your words to go.")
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
            Text("Polishing is \(model.cleanup.enabled ? "on" : "off"). Settings → Dictation → Automatic polishing.")
                .font(
                    Look.reading)
            HStack(spacing: 16) {
                primary("Done") {
                    if MainWindow.settings.presentingSetup { model.setupOpen = false } else { go(.goodbye) }
                }
                if choice == nil && !draft.text.isEmpty {
                    Button("Try polishing…", action: providers).buttonStyle(.plain)
                }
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
                if page == .practice && !listening && model.phase != .working {
                    Button("Back") { go(.welcome, backwards: true) }.buttonStyle(.plain)
                    Button("Skip") { go(.finish) }.buttonStyle(.plain)
                } else if page == .draft && !polishing {
                    Button("Try again") { go(.practice, backwards: true) }.buttonStyle(.plain)
                } else if page == .confirm {
                    Button("Back") { go(.result, backwards: true) }.buttonStyle(.plain)
                }
            }
        }.font(Look.readingMedium)
    }
}
