import SwiftUI

/// Gives the app model a way to open Morse Settings, which only a view can do.
/// Put on the menu bar label, which exists for the app's whole life.
struct OpensSettings: ViewModifier {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.task { [model, openWindow] in
            model.openSettings = { MainWindow.openSettings(with: openWindow, at: $0) }
            model.openMain = { MainWindow.open(with: openWindow) }
            model.meetings.openPage = { MainWindow.open(with: openWindow, at: .meetings) }
            // The first launch ever: the window opens on the setup screen, once.
            if model.startSetupAtLaunch() {
                MainWindow.open(with: openWindow, at: MainWindow.settings.presentingSetup ? .settings : .home)
            }
        }
    }
}
