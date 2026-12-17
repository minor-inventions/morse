import AppKit
import MorseCore
import SwiftUI

@main
struct MorseApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model: AppModel
    @State private var updates = Updates()

    init() {
        // Before anything reads preferences.
        Self.settleCopies()
        _model = State(initialValue: AppModel())
    }

    /// Morse and Morse Dev can both be installed (ADR 0088). Morse Dev starts from a copy of
    /// Morse's settings, history and words, once. Opening one quits the other, so only one
    /// answers the shortcuts.
    private static func settleCopies() {
        let me = AppIdentity.current
        let log = Log.make("launch")
        if !AppDefaults.snapshotting,
            let adopted = me.adoptRelease(
                UserDefaults.standard.persistentDomain(forName: AppIdentity.release.bundleID),
                into: .standard, skipping: [AppModel.askedForAccessibilityKey])
        {
            let files = adopted.files.joined(separator: ", ")
            log.notice(
                "launch: copied \(adopted.settings, privacy: .public) settings and [\(files, privacy: .public)] from Morse"
            )
        }
        for other in NSRunningApplication.runningApplications(withBundleIdentifier: me.other.bundleID) {
            other.terminate()
            log.notice(
                "launch: asked \(me.other.name, privacy: .public) (\(other.processIdentifier, privacy: .public)) to quit"
            )
        }
    }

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
            MainView(model: model, updates: updates)
        }
        .commands { SettingsCommand() }
        // Room for the weekly summary beside the dictations, while still fitting
        // a 13" MacBook Air (1470x956 points) with the Dock showing.
        .defaultSize(width: 1100, height: 720)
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
        guard let control = model?.control else { return .terminateNow }
        control.close()
        guard let stopping = control.desktop.stopDriver() else { return .terminateNow }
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
