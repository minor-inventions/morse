import MorseText
import SwiftUI

/// The main window's pages, and a way into Settings at the bottom.
struct MainSidebar: View {
    @Binding var page: MainView.Page

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            ForEach(MainView.Page.sidebar) { item in
                SidebarButton(title: item.title, symbol: item.symbol, selected: page == item) { page = item }
            }
            Spacer(minLength: 0)
            ForEach(MainView.Page.footer) { item in
                SidebarButton(title: item.title, symbol: item.symbol, selected: page == item, shortcut: "⌘,") {
                    MainWindow.settings.show()
                    page = item
                }
                .help("\(item.title) (⌘,)")
                .padding(.bottom, Look.Space.x8)
            }
        }
        .padding(.horizontal, Look.Space.x8)
        .padding(.top, Look.Space.x4)
    }
}

extension MainView {
    enum Page: String, CaseIterable, Identifiable {
        // Preserve saved selections, including "home" for Dictation and "words" for Dictionary.
        // A page that's gone ("assistant", "questions") opens Dictation.
        case home, meetings, words, insights, settings
        var id: Self { self }

        static let sidebar = SettingsPresentation.sidebar.compactMap { Page(rawValue: $0.0) }
        static let footer = SettingsPresentation.footer.compactMap { Page(rawValue: $0.0) }
        private static let titles = Dictionary(
            uniqueKeysWithValues: SettingsPresentation.sidebar + SettingsPresentation.footer)

        var title: String { Self.titles[rawValue] ?? rawValue }

        var symbol: String {
            switch self {
            case .home: "waveform"
            case .meetings: "person.2"
            case .words: "book"
            case .insights: "text.alignleft"
            case .settings: "gearshape"
            }
        }
    }
}
