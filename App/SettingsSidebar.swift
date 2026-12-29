import SwiftUI

/// The main window's pages, and a way into Settings at the bottom.
struct MainSidebar: View {
    @Binding var page: MainView.Page

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            ForEach(MainView.Page.allCases.filter { $0 != .settings }) { item in
                SidebarButton(title: item.title, symbol: item.symbol, selected: page == item) { page = item }
            }
            Spacer(minLength: 0)
            SidebarButton(title: "Settings", symbol: "gearshape", selected: page == .settings, shortcut: "⌘,") {
                MainWindow.settings.show()
                page = .settings
            }
            .help("Settings (⌘,)")
            .padding(.bottom, Look.Space.x8)
        }
        .padding(.horizontal, Look.Space.x8)
        .padding(.top, Look.Space.x4)
    }
}

extension MainView {
    enum Page: String, CaseIterable, Identifiable {
        // Preserve saved selections, including "home" for Dictation and "words" for Dictionary.
        // A saved "questions" (the old Assistant page) opens Dictation.
        case home, assistant, meetings, words, insights, settings
        var id: Self { self }

        var title: String {
            switch self {
            case .home: "Dictation"
            case .assistant: "Assistant"
            case .meetings: "Meetings"
            case .words: "Dictionary"
            case .insights: "Insights"
            case .settings: "Settings"
            }
        }

        var symbol: String {
            switch self {
            case .home: "waveform"
            case .assistant: "bubble.left.and.bubble.right"
            case .meetings: "person.2"
            case .words: "book"
            case .insights: "text.alignleft"
            case .settings: "gearshape"
            }
        }
    }
}
