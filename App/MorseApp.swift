import SwiftUI

@main
struct MorseApp: App {
    @State private var model = AppModel()
    @State private var updates = Updates()

    var body: some Scene {
        MenuBarExtra {
            StatusView(model: model, updates: updates)
        } label: {
            Image(model.mark.image)
                .accessibilityLabel(model.mark.label)
                .snapshots(model).modifier(OpensSettings(model: model))
        }
        .menuBarExtraStyle(.window)

        Window("Morse", id: SettingsWindow.id) {
            SettingsView(model: model)
        }
        .defaultSize(width: 920, height: 640)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
    }
}
