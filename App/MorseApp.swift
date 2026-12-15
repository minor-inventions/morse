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

        Window("Morse", id: MainWindow.id) {
            MainView(model: model)
        }
        .commands { SettingsCommand() }
        .defaultSize(width: 920, height: 640)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Window("Settings", id: SettingsWindow.id) {
            SettingsView(model: model)
        }
        .defaultSize(width: 760, height: 560)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        WindowGroup("Coding task", id: CodingReview.windowID, for: UUID.self) { $id in
            if let id, let review = model.codingReviews[id] {
                CodingReviewView(review: review)
                    .onDisappear { model.codingReviews[id] = nil }
            }
        }
        .commandsRemoved()
        .defaultSize(width: 900, height: 640)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
    }
}
