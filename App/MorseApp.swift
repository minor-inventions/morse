import AppKit
import MorseCore
import SwiftUI

@main
struct MorseApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model: AppModel
    @State private var updates: Updates

    init() {
        // Before anything reads preferences.
        guard AppDefaults.launch != .refused else { exit(EXIT_FAILURE) }
        Self.settleCopies()
        _updates = State(initialValue: Updates())
        _model = State(initialValue: AppModel())
    }

    /// Morse and Morse Dev can both be installed (ADR 0088). Morse Dev starts from a copy of
    /// Morse's settings, history and words, once. Only installed Morse may retire Dev.
    private static func settleCopies() {
        let me = AppIdentity.current
        let log = Log.make("launch")
        if Bundle.main.bundleIdentifier == AppIdentity.dev.bundleID, !AppDefaults.snapshotting,
            let adopted = me.adoptRelease(
                UserDefaults.standard.persistentDomain(forName: AppIdentity.release.bundleID),
                into: .standard, skipping: [AppModel.askedForAccessibilityKey])
        {
            let files = adopted.files.joined(separator: ", ")
            log.notice(
                "launch: copied \(adopted.settings, privacy: .public) settings and [\(files, privacy: .public)] from Morse"
            )
        }
        guard AppDefaults.launch == .installed else { return }
        for other in NSRunningApplication.runningApplications(withBundleIdentifier: AppIdentity.dev.bundleID) {
            other.terminate()
            log.notice(
                "launch: asked Morse Dev (\(other.processIdentifier, privacy: .public)) to quit"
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
        guard let doing = model?.doing else { return .terminateNow }
        Task {
            await doing.stop()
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
