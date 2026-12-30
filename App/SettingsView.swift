import MorseCore
import MorseModels
import MorseShell
import MorseSpeech
import SwiftUI

struct SettingsView: View {
    let model: AppModel
    let updates: Updates
    private var navigation: SettingsNavigation { MainWindow.settings }
    @AppStorage(PillPosition.key, store: AppDefaults.shared) private var position = PillPosition.automatic
    @State private var welcome = false
    @AppStorage("chatGPTPlanExplained", store: AppDefaults.shared) private var explained = false

    private var readyPlans: [UUID] {
        model.assistant.chatGPTIDs.filter { model.providers.profile(.chatGPT($0))?.status == .ready }
    }

    var body: some View {
        GeometryReader { space in
            let inset = Look.inset(for: space.size.width)
            VStack(alignment: .leading, spacing: 0) {
                PageBar(
                    title: navigation.screen?.title ?? MainView.Page.settings.title,
                    compact: inset == Look.formMargin, navigation: navigation.screen == nil ? nil : navigation
                ) { EmptyView() }
                .frame(maxWidth: Look.formWidth, alignment: .leading)
                .padding(.horizontal, inset)
                content(inset: inset)
                    .id(navigation.visit)
            }
            .foregroundStyle(Look.ink)
        }
        .toolbar { ToolbarSteady() }
        // The sign-in row disappears as soon as the catalog replaces it. Keep the
        // first-use notice here so it survives that transition and page navigation.
        .onChange(of: readyPlans) { before, after in
            guard !explained, after.contains(where: { !before.contains($0) }) else { return }
            welcome = true
        }
        // OpenAI's wording: developers.openai.com/siwc/ui-ux-guidelines
        .alert("You’re using your ChatGPT plan", isPresented: $welcome) {
            Button("Got it") { explained = true }
        } message: {
            Text("Eligible usage in this app uses your ChatGPT plan. Manage usage in your ChatGPT settings.")
        }
        .task(id: model.speechModels.active) { await model.library.refresh() }
    }

    @ViewBuilder private func content(inset: CGFloat) -> some View {
        switch navigation.screen {
        case .shortcuts:
            ShortcutsSettings(model: model).pageForm(inset: inset)
        case .defaults(let item):
            DefaultsReview(model: model, item: item, inset: inset)
        case .review(let choice):
            if let item = choice.item {
                DefaultsReview(model: model, item: item, single: choice, inset: inset)
            }
        default:
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: navigation.screen == nil ? Look.Space.x24 : Look.Space.x16) {
                        if let screen = navigation.screen {
                            detail(screen)
                        } else {
                            SettingsOverview(model: model, updates: updates)
                        }
                    }
                    .padding(.bottom, Look.Space.x32)
                    .modifier(PageColumn(inset: inset))
                }.onAppear {
                    if navigation.screen == .local && navigation.stack.dropLast().last == .search {
                        proxy.scrollTo(LocalAsset.appSearch, anchor: .bottom)
                    }
                }
            }
        }
    }

    @ViewBuilder private func detail(_ screen: SettingsNavigation.Screen) -> some View {
        switch screen {
        case .shortcuts, .defaults, .review: EmptyView()
        case .position: PositionChoice(position: $position)
        case .meetings: MeetingPreferences(notes: model.meetings.notes)
        case .dictation: DictationSettings(model: model)
        case .accounts: ProvidersSettingsView(model: model)
        case .assistantModels: ModelPicker(model: model, task: .assistant, changingAssistant: true)
        case .macAccess: AssistantAccessSettings(model: model)
        case .memory: MemorySettings(model: model)
        case .updates: UpdateSettings(updates: updates)
        case .local: LocalModelList(model: model)
        case .search: FileSettings(model: model)
        case .agents: AgentsSettings(setup: model.agentHooks)
        case .task(let task): ModelPicker(model: model, task: task)
        case .add(let task): AddProvider(model: model, task: task)
        case .connection(let item):
            ConnectionDetail(model: model, item: item) { connected in
                if let connected { navigation.connected(connected) } else { navigation.back() }
            }
        case .editor(let task, let item, let draft):
            AssistantModelField(settings: model.providers, task: task, item: item, previous: draft) { choice in
                navigation.push(.review(choice))
            }
        }
    }
}

/// A page's reading column inside a scroll area that spans the page: the column keeps the
/// settings width and side margin, and the scroll bar rides the window's edge, not the rows.
struct PageColumn: ViewModifier {
    let inset: CGFloat

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: Look.formWidth, alignment: .topLeading)
            .padding(.horizontal, inset)
            .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

extension View {
    func pageForm(inset: CGFloat) -> some View {
        scrollContentBackground(.hidden)
            .contentMargins(.leading, inset - Look.formMargin, for: .scrollContent)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// A model downloading or loading, shown in Settings and in the popover.
struct ModelProgress: View {
    let loading: SpeechModels.Loading

    var body: some View {
        switch loading.stage {
        case .downloading:
            ProgressView(value: min(1, loading.progress)) {
                Text("Downloading \(loading.model.name): \(Int(loading.progress * 100))%")
                    .font(Look.body, tabular: true)
            }
        case .preparing:
            ProgressView(value: min(1, loading.progress)) {
                Text("Preparing \(loading.model.name)…")
            }
        case .opening:
            ProgressView {
                Text("Loading \(loading.model.name)…")
            }
            .progressViewStyle(.linear)
        }
    }
}
