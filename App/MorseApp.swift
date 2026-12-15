import SwiftUI

@main
struct MorseApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel()
    @State private var updates = Updates()

    var body: some Scene {
        MenuBarExtra {
            StatusView(model: model, updates: updates)
        } label: {
            Image(model.mark.image)
                .accessibilityLabel(model.mark.label)
                .snapshots(model).modifier(OpensSettings(model: model))
                .task { delegate.model = model }
        }
        .menuBarExtraStyle(.window)

        Window("Morse", id: MainWindow.id) {
            MainView(model: model)
        }
        .commands { SettingsCommand() }
        // Room for Home's last-7-days column beside the history (HomeColumn), and it still fits
        // a 13" MacBook Air (1470x956 points) with the Dock showing.
        .defaultSize(width: 1100, height: 720)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Window("Settings", id: SettingsWindow.id) {
            SettingsView(model: model)
        }
        .defaultSize(SettingsWindow.defaultSize)
        .defaultWindowPlacement { _, _ in SettingsWindow.placement() }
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

/// Opening Morse while it runs (from Finder, Spotlight or Launchpad) shows the main
/// window. Morse has no Dock icon, and its mark can be hidden: behind the notch when the
/// menu bar is full, or turned off in System Settings. Without this, a second open did
/// nothing and left no way in.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let control = model?.control, control.visible else { return .terminateNow }
        let stopping = control.desktop.stopDriver()
        control.close(resumeWake: false)
        guard let stopping else { return .terminateNow }
        Task {
            await stopping.value
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        model?.openMain()
        // We opened the window ourselves; AppKit and SwiftUI have nothing left to do.
        return false
    }
}
