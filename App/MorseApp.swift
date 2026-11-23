import KeyboardShortcuts
import SwiftUI

extension KeyboardShortcuts.Name {
    static let dictate = Self("dictate", default: .init(.space, modifiers: [.option]))
    /// Held like dictate; the text is cleaned up by the user's chosen model before it's pasted.
    static let cleanup = Self("cleanup", default: .init(.space, modifiers: [.option, .shift]))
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
            SettingsView(speechModels: model.speechModels, cleanup: model.cleanup)
        }
        .defaultSize(width: 720, height: 440)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
    }
}
