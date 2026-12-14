import SwiftUI

/// The three main destinations stay put when the settings pages are open.
struct SettingsSidebar: View {
    @Binding var section: SettingsView.Section

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SidebarTitle()
                .padding(.leading, 20)
                .padding(.top, Look.headerTop)
            List(selection: Binding($section)) {
                page(.home)
                page(.questions)
                page(.words)
                if section.isSetting {
                    Section {
                        page(.shortcuts)
                        page(.speech)
                        page(.cleanup)
                        page(.assistant)
                        page(.providers)
                    } header: {
                        Text("Settings").font(.callout.weight(.medium)).foregroundStyle(Look.quiet)
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)

            if !section.isSetting {
                Button {
                    section = .shortcuts
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "gearshape").font(.title3).frame(width: 18)
                        Text("Settings")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.weight(.medium))
                    }
                    .foregroundStyle(Look.quiet)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Settings")
                .padding(10)
            }
        }
    }

    private func page(_ item: SettingsView.Section) -> some View {
        SidebarLabel(item: item, current: section == item).tag(item)
    }
}

/// One sidebar page. The list highlights a row on mouse-down, before the selection
/// changes on mouse-up: the label follows the highlight, so it never sits quiet-colored
/// on the accent color (unreadable for the length of a click).
private struct SidebarLabel: View {
    let item: SettingsView.Section
    let current: Bool
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        let highlighted = prominence == .increased
        Label {
            Text(item == .assistant ? "Model & Voice" : item.title)
                .fontWeight(current || highlighted ? .semibold : .regular)
                .foregroundStyle(
                    highlighted ? AnyShapeStyle(.primary) : AnyShapeStyle(current ? Color.primary : Look.quiet)
                )
                .padding(.leading, 6)
        } icon: {
            Image(systemName: item.symbol)
                .foregroundStyle(highlighted ? AnyShapeStyle(.primary) : AnyShapeStyle(Look.quiet))
        }
        .padding(.vertical, 3)
    }
}

extension SettingsView {
    enum Section: String, CaseIterable, Identifiable {
        // Keep the saved page names, including "words" for Dictionary and "assistant" for configuration.
        case home, questions, words, shortcuts, speech, cleanup, assistant, providers
        var id: Self { self }

        var isSetting: Bool {
            switch self {
            case .home, .questions, .words: false
            case .shortcuts, .speech, .cleanup, .assistant, .providers: true
            }
        }

        var title: String {
            switch self {
            case .home: "History"
            case .questions: "Assistant"
            case .shortcuts: "Keys"
            case .speech: "Speech"
            case .words: "Dictionary"
            case .cleanup: "Cleanup"
            case .assistant: "Assistant settings"
            case .providers: "Providers"
            }
        }

        var symbol: String {
            switch self {
            case .home: "clock"
            case .questions: "bubble.left.and.bubble.right"
            case .shortcuts: "keyboard"
            case .speech: "waveform"
            case .words: "book"
            case .cleanup: "text.alignleft"
            case .assistant: "slider.horizontal.3"
            case .providers: "square.stack.3d.up"
            }
        }
    }
}
