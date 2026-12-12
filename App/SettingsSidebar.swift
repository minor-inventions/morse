import MorseCore
import SwiftUI

/// History and its app filters use the same column as the settings destinations.
/// Only the existing settings section is restored when Morse opens again.
struct SettingsSidebar: View {
    @Binding var section: SettingsView.Section
    @Binding var appID: String?
    let apps: [HistorySearch.App]

    private enum Destination: Hashable {
        case page(SettingsView.Section)
        case app(String)
    }

    private var selection: Binding<Destination?> {
        Binding {
            if section == .home, let appID { return .app(appID) }
            return .page(section)
        } set: { destination in
            switch destination {
            case .page(let page):
                appID = nil
                section = page
            case .app(let id):
                appID = id
            case nil: break
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SidebarSignature()
                .padding(.leading, 20)
                .padding(.top, Look.headerTop)
            List(selection: selection) {
                page(.home)
                if section != .home {
                    Section {
                        ForEach(SettingsView.Section.allCases.filter { $0 != .home }) { page($0) }
                    } header: {
                        heading("Settings")
                    }
                } else if !apps.isEmpty {
                    Section {
                        ForEach(apps) { app in
                            Label {
                                Text(app.name).lineLimit(1).truncationMode(.middle)
                            } icon: {
                                AppIcon(bundleID: app.id)
                            }
                            .padding(.vertical, 3)
                            .tag(Destination.app(app.id))
                        }
                    } header: {
                        heading("Apps")
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)

            if section == .home {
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
                .buttonStyle(.plain)
                .accessibilityLabel("Settings")
                .padding(10)
            }
        }
    }

    private func page(_ item: SettingsView.Section) -> some View {
        Label {
            Text(item.title)
        } icon: {
            Image(systemName: item.symbol).foregroundStyle(Look.quiet)
        }
        .padding(.vertical, 3)
        .tag(Destination.page(item))
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.callout.weight(.medium)).foregroundStyle(Look.quiet)
    }
}
