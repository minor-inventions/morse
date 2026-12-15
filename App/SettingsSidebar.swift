import SwiftUI

/// The main window's pages, and a way into Settings at the bottom.
struct MainSidebar: View {
    @Binding var page: MainView.Page
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SidebarTitle()
                .padding(.leading, 20)
                .padding(.top, Look.toolbarSidebarTitleTop)
                .padding(.bottom, Look.sidebarTitleBottom)
            List(selection: Binding($page)) {
                ForEach(MainView.Page.allCases) { item in
                    SidebarRow(title: item.title, symbol: item.symbol, selected: page == item).tag(item)
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)

            Button {
                SettingsWindow.open(with: openWindow)
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "gearshape").font(.title3).frame(width: 18)
                    Text("Settings…").lineLimit(1).fixedSize()
                    Spacer(minLength: 4)
                    Text("⌘,").font(.callout).fixedSize()
                }
                .foregroundStyle(Look.quiet)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Settings")
            .help("Settings (⌘,)")
            .padding(10)
        }
    }
}

/// Settings' own pages, and which Morse this is.
struct SettingsSidebar: View {
    @Binding var section: SettingsView.Section

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SidebarTitle(title: "Settings", showsMark: false)
                .padding(.leading, 20)
                .padding(.top, Look.sidebarTitleTop)
                .padding(.bottom, Look.sidebarTitleBottom)
            List(selection: Binding($section)) {
                ForEach(SettingsView.Section.allCases) { item in
                    SidebarRow(title: item.title, symbol: item.symbol, selected: section == item).tag(item)
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)

            Text("Morse \(Self.version)")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(Look.quiet)
                .textSelection(.enabled)
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
        }
    }

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }
}

/// One sidebar page. The list highlights a row on mouse-down, before the selection
/// changes on mouse-up: the label follows the highlight, so it never sits quiet-colored
/// on the accent color (unreadable for the length of a click).
private struct SidebarRow: View {
    let title: String
    let symbol: String
    let selected: Bool
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        let highlighted = prominence == .increased
        Label {
            Text(title)
                .fontWeight(selected || highlighted ? .semibold : .regular)
                .foregroundStyle(
                    highlighted ? AnyShapeStyle(.primary) : AnyShapeStyle(selected ? Color.primary : Look.quiet)
                )
                .padding(.leading, 6)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(highlighted ? AnyShapeStyle(.primary) : AnyShapeStyle(Look.quiet))
        }
        .padding(.vertical, 3)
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
