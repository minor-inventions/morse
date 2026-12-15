import SwiftUI

/// The main window: Home, Assistant, Dictionary and Settings, or setup on the first launch.
struct MainView: View {
    let model: AppModel
    let updates: Updates
    @State private var home = HistoryPage()
    @State private var questions = HistoryPage()
    @AppStorage(MainWindow.pageKey, store: AppDefaults.shared) private var page = Page.home
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if model.setupOpen && page != .settings {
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
        // Home and Assistant draw their own top row, with their controls.
        let copied = page == .home ? home.copied != nil : page == .questions && questions.copied != nil
        return SidebarLayout(selection: page, copied: copied) {
            MainSidebar(page: timedPage)
        } page: {
            switch page {
            case .home: HomeView(model: model, scope: .dictations, state: home)
            case .questions:
                HomeView(
                    model: model, scope: .questions, state: questions,
                    openAssistantSettings: { MainWindow.openSettings(with: openWindow, at: .assistant) },
                    openShortcuts: { MainWindow.openSettings(with: openWindow, at: .shortcuts) })
            case .settings: SettingsView(model: model, updates: updates)
            case .words:
                SettingsPage { WordsSettings() }
            }
        }
        .navigationTitle(page.title)
        .toolbar(removing: .title)
    }
}
