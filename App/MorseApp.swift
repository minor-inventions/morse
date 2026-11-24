import SwiftUI

@main
struct MorseApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            StatusView(model: model)
        } label: {
            Text(model.mark).snapshots(model).modifier(OpensSettings(model: model))
        }
        .menuBarExtraStyle(.window)

        Window("Morse Settings", id: SettingsWindow.id) {
            SettingsView(model: model)
        }
        .defaultSize(width: 720, height: 440)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
    }
}
