import SwiftUI

/// The main window: History, Assistant and Dictionary, or setup on the first launch.
/// The window and each split column get separate top safe areas from SwiftUI.
struct MainView: View {
    let model: AppModel
    @AppStorage(MainWindow.pageKey, store: AppDefaults.shared) private var page = Page.home
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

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
        // Read the window's contrast before the split view creates its own sidebar environment.
        let opaque = reduceTransparency || contrast == .increased
        return NavigationSplitView {
            MainSidebar(page: timedPage)
                .toolbar(removing: .sidebarToggle)
                .background(Look.paper.opacity(opaque ? 1 : 0.32))
                .ignoresSafeArea(.container, edges: .top)
                .navigationSplitViewColumnWidth(min: 168, ideal: 196, max: 260)
        } detail: {
            Group {
                switch page {
                case .home: HomeView(model: model, scope: .dictations)
                case .questions:
                    HomeView(model: model, scope: .questions) {
                        SettingsWindow.open(with: openWindow, at: .assistant)
                    }
                case .words:
                    SettingsPage(page.title, top: Look.toolbarClearance) { WordsSettings() }
                        .toolbar { SidebarSteady() }
                }
            }
            .ignoresSafeArea(.container, edges: .top)
            .navigationTitle(page.title)
            .toolbar(removing: .title)
        }
    }
}

/// Home and Assistant have toolbar controls, which give the sidebar its full-height panel. A
/// page without any keeps one invisible item, so the sidebar doesn't jump between pages.
private struct SidebarSteady: ToolbarContent {
    var body: some ToolbarContent {
        if #available(macOS 26, *) {
            ToolbarItem(placement: .primaryAction) {
                Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
            }
            .sharedBackgroundVisibility(.hidden)
        }
    }
}
