import SwiftUI

/// The main window: Dictation, Assistant, Meetings, Dictionary, Insights and Settings, or setup on the first launch.
struct MainView: View {
    let model: AppModel
    let updates: Updates
    @State private var home = HistoryPage()
    @AppStorage(MainWindow.pageKey, store: AppDefaults.shared) private var page = Page.home

    var body: some View {
        Group {
            if model.setupOpen && (page != .settings || MainWindow.settings.presentingSetup) {
                SetupView(model: model)
            } else {
                pages
            }
        }
        .font(Look.body)
        .frame(minWidth: 560, minHeight: 340)
        .ignoresSafeArea(.container, edges: .top)
        .toolbarBackground(.hidden, for: .windowToolbar)
        .containerBackground(.clear, for: .window)
        .background(WindowStyle(frameName: "MorseSettings"))
    }

    /// The sidebar's selection, timed from click to drawn (`ClickTiming`).
    private var timedPage: Binding<Page> {
        Binding(
            get: { page },
            set: { new in
                if new != page { ClickTiming.start("section " + new.rawValue) }
                page = new
            })
    }

    private var pages: some View {
        SidebarLayout(selection: page, copied: page == .home && home.copied != nil) {
            MainSidebar(page: timedPage)
        } page: {
            switch page {
            case .home:
                HomeView(model: model, state: home) {
                    MainWindow.settings.show(.dictation, returningTo: .home)
                    timedPage.wrappedValue = .settings
                }
            case .assistant:
                AssistantPage(model: model) {
                    MainWindow.settings.show(.assistant, returningTo: .assistant)
                    timedPage.wrappedValue = .settings
                }
            case .settings: SettingsView(model: model, updates: updates)
            case .meetings: MeetingsPage(model: model, notes: model.meetings.notes)
            case .insights: InsightsView(model: model)
            case .words:
                GeometryReader { space in
                    let inset = Look.inset(for: space.size.width)
                    VStack(alignment: .leading, spacing: 0) {
                        PageBar(title: page.title, compact: inset == Look.formMargin) { EmptyView() }
                            .padding(.horizontal, inset)
                        WordsSettings().pageForm(inset: inset)
                    }
                }
                .toolbar { ToolbarSteady() }
            }
        }
        .navigationTitle(page.title)
        .toolbar(removing: .title)
    }
}
