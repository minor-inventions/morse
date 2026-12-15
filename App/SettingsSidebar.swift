import SwiftUI

/// The main window's pages, and a way into Settings at the bottom.
struct MainSidebar: View {
    @Binding var page: MainView.Page
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x2) {
            ForEach(MainView.Page.allCases) { item in
                SidebarButton(title: item.title, symbol: item.symbol, selected: page == item) { page = item }
            }
            Spacer(minLength: 0)
            Button {
                SettingsWindow.open(with: openWindow)
            } label: {
                Image(systemName: "gearshape")
                    .frame(width: Look.hitTarget + Look.Space.x4, height: Look.hitTarget + Look.Space.x4)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(Look.quiet)
            .accessibilityLabel("Settings")
            .help("Settings (⌘,)")
            .padding(.bottom, Look.Space.x8)
        }
        .padding(.horizontal, Look.Space.x8)
        .padding(.top, Look.Space.x4)
    }
}

/// Settings' own pages, and which Morse this is.
struct SettingsSidebar: View {
    @Binding var section: SettingsView.Section

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x2) {
            ForEach(SettingsView.Section.allCases) { item in
                SidebarButton(title: item.title, symbol: item.symbol, selected: section == item) { section = item }
            }
            Spacer(minLength: 0)
            Text("Morse \(Self.version)")
                .font(Look.meta)
                .monospacedDigit()
                .foregroundStyle(Look.quiet)
                .textSelection(.enabled)
                .padding(.horizontal, Look.Space.x8)
                .padding(.bottom, Look.Space.x16)
        }
        .padding(.horizontal, Look.Space.x8)
        .padding(.top, Look.Space.x4)
    }

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }
}

extension MainView {
    enum Page: String, CaseIterable, Identifiable {
        // Keep the saved page names, including "words" for Dictionary.
        case home, questions, words
        var id: Self { self }

        var title: String {
            switch self {
            case .home: "Home"
            case .questions: "Assistant"
            case .words: "Dictionary"
            }
        }

        var symbol: String {
            switch self {
            case .home: "house"
            case .questions: "bubble.left.and.bubble.right"
            case .words: "book"
            }
        }
    }
}

extension SettingsView {
    enum Section: String, CaseIterable, Identifiable {
        // Keep the saved page names, including "assistant" for Model & Voice.
        case shortcuts, speech, cleanup, assistant, providers
        var id: Self { self }

        var title: String {
            switch self {
            case .shortcuts: "Keys"
            case .speech: "Speech"
            case .cleanup: "Cleanup"
            case .assistant: "Model & Voice"
            case .providers: "Providers"
            }
        }

        var symbol: String {
            switch self {
            case .shortcuts: "keyboard"
            case .speech: "waveform"
            case .cleanup: "text.alignleft"
            case .assistant: "slider.horizontal.3"
            case .providers: "square.stack.3d.up"
            }
        }
    }
}
