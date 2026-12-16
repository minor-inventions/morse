import MorseCore
import MorseModels
import MorseSpeech
import SwiftUI

struct SettingsView: View {
    let model: AppModel
    let updates: Updates
    private var navigation: SettingsNavigation { MainWindow.settings }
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
                content(inset: inset, short: space.size.height < Look.settingsHeight)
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

    @ViewBuilder private func content(inset: CGFloat, short: Bool) -> some View {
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
            ScrollView {
                VStack(alignment: .leading, spacing: navigation.screen == nil ? Look.Space.x24 : Look.Space.x16) {
                    if let screen = navigation.screen {
                        detail(screen)
                    } else {
                        ProvidersSettingsView(model: model, short: short)
                    }
                }
                .padding(.bottom, Look.Space.x32)
                .modifier(PageColumn(inset: inset))
            }
        }
    }

    @ViewBuilder private func detail(_ screen: SettingsNavigation.Screen) -> some View {
        switch screen {
        case .shortcuts, .defaults, .review: EmptyView()
        case .updates: UpdateSettings(updates: updates)
        case .local: LocalModelList(model: model)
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

private struct UpdateSettings: View {
    let updates: Updates
    @AppStorage(UpdateFeed.betaUpdatesKey, store: AppDefaults.shared) private var beta = false
    var body: some View {
        HStack {
            Text(SettingsView.version).font(Look.body, tabular: true).textSelection(.enabled)
            Spacer()
            if updates.isAvailable {
                Button("Check for Updates…") { updates.checkNow() }.reviewButton()
            }
        }
        if updates.hasBeta && updates.isAvailable {
            Hairline()
            Toggle("Get beta updates", isOn: $beta).toggleStyle(.checkbox)
        } else if !updates.isAvailable {
            Text("This build has no update feed.").settingsNote()
        }
    }
}

extension SettingsView {
    static var version: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        return "Morse " + version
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
