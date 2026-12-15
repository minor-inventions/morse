import SwiftUI

/// The main window: History, Assistant and Dictionary, or setup on the first launch.
struct MainView: View {
    let model: AppModel
    @AppStorage(MainWindow.pageKey, store: AppDefaults.shared) private var page = Page.home
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if model.setupOpen {
                SetupView(model: model)
            } else {
                pages
            }
        }
        .frame(minWidth: 560, minHeight: 340)
        .ignoresSafeArea(.container, edges: .top)
        .toolbarBackground(.hidden, for: .windowToolbar)
        // The frame name from when Settings lived here too, so the window keeps its size.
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
        SidebarLayout(title: page == .words ? page.title : nil, appName: "Morse", showsMark: true) {
            MainSidebar(page: timedPage)
        } page: {
            switch page {
            case .home: HomeView(model: model, scope: .dictations)
            case .questions:
                HomeView(
                    model: model, scope: .questions,
                    openAssistantSettings: { SettingsWindow.open(with: openWindow, at: .assistant) },
                    openShortcuts: { SettingsWindow.open(with: openWindow, at: .shortcuts) })
            case .words:
                SettingsPage { WordsSettings() }
            }
        }
        .navigationTitle(page.title)
        .toolbar(removing: .title)
    }
}
