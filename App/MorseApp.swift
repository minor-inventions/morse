import KeyboardShortcuts
import SwiftUI

extension KeyboardShortcuts.Name {
    static let dictate = Self("dictate", default: .init(.space, modifiers: [.option]))
}

@main
struct MorseApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            StatusView(model: model)
        } label: {
            Text(model.mark).snapshots(model)
        }
        .menuBarExtraStyle(.window)

        Window("Morse Settings", id: SettingsWindow.id) {
            SettingsView(speechModels: model.speechModels)
        }
        .defaultSize(width: 720, height: 440)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
    }
}
