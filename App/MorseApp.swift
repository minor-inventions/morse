import AppKit
import Combine
import MorseCore
import SwiftUI

#if DEBUG
    import MorseBenchmarks

    /// Discard physical input before it reaches capture windows, even a focused
    /// text field. Direct fixture actions on a view or window still work.
    final class SnapshotApplication: NSApplication {
        override func sendEvent(_ event: NSEvent) {
            switch event.type {
            case .appKitDefined, .applicationDefined, .periodic: super.sendEvent(event)
            default: break
            }
        }
    }
#endif

@main
enum MorseMain {
    @MainActor static func main() {
        #if DEBUG && !LIVE_TEST
            if CommandLine.arguments.dropFirst().first == "--planner-benchmark" {
                let application = NSApplication.shared
                Task { @MainActor in
                    let passed = await PlannerBenchmark.run()
                    exit(passed ? EXIT_SUCCESS : EXIT_FAILURE)
                }
                application.run()
                return
            }
            if CommandLine.arguments.dropFirst().first == "--page-eval" {
                let application = NSApplication.shared
                Task { @MainActor in exit(await PageEval.run() ? EXIT_SUCCESS : EXIT_FAILURE) }
                application.run()
                return
            }
            if ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_CLAUDE"] == "1" {
                guard AppDefaults.snapshotting, Bundle.main.bundleIdentifier == AppIdentity.dev.bundleID else {
                    exit(EXIT_FAILURE)
                }
                Task { @MainActor in
                    do {
                        try await ClaudeCodeTrial.run()
                        exit(EXIT_SUCCESS)
                    } catch {
                        print("Claude Code fixture failed.")
                        exit(EXIT_FAILURE)
                    }
                }
                dispatchMain()
            }
        #endif
        #if DEBUG
            if AppDefaults.snapshotting {
                guard SnapshotApplication.shared is SnapshotApplication else { exit(EXIT_FAILURE) }
            }
        #endif
        MorseApp.main()
    }
}

struct MorseApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model: AppModel
    @State private var updates: Updates

    init() {
        // Before anything reads preferences.
        guard AppDefaults.launch != .refused,
            AppDefaults.launch == .installed || AppDefaults.snapshotting || AppIdentity.current.isDev
        else { exit(EXIT_FAILURE) }
        let retiring = Self.settleCopies()
        let updates = Updates()
        _updates = State(initialValue: updates)
        let model = AppModel()
        #if !LIVE_TEST
            #if DEBUG
                let debug = true
            #else
                let debug = false
            #endif
            let environment = ProcessInfo.processInfo.environment
            let testing =
                AppDefaults.captureRequested || environment["MORSE_LIVE_TEST"] == "1"
                || environment["MORSE_SNAPSHOT_CLAUDE"] != nil
            updates.followChannel { [weak model] status in
                let available = status.offersClaudeCode(
                    launch: AppDefaults.launch, debug: debug, testing: testing)
                model?.providers.setClaudeCodeAvailable(available)
            }
            if model.providers.offersClaudeSetup {
                Task { await model.providers.restoreClaudeChoice() }
            }
        #endif
        _model = State(initialValue: model)
        // Quit is asynchronous. Carbon may have refused a combination while
        // Dev still held it, even though KeyboardShortcuts cached it as registered.
        for dev in retiring {
            Task {
                let exited = dev.publisher(for: \.isTerminated, options: [.initial, .new])
                for await terminated in exited.values where terminated {
                    model.keyMonitor.reclaimShortcuts()
                    break
                }
            }
        }
    }

    /// Morse and Morse Dev can both be installed (ADR 0088). Import only on request. Only installed Morse may retire Dev.
    private static func settleCopies() -> [NSRunningApplication] {
        let me = AppIdentity.current
        let log = Log.make("launch")
        if Bundle.main.bundleIdentifier == AppIdentity.dev.bundleID, !AppDefaults.snapshotting,
            let adopted = me.adoptRelease(
                UserDefaults.standard.persistentDomain(forName: AppIdentity.release.bundleID),
                into: .standard, environment: ProcessInfo.processInfo.environment,
                skipping: [AppModel.askedForAccessibilityKey])
        {
            let files = adopted.files.joined(separator: ", ")
            log.notice(
                "launch: copied \(adopted.settings, privacy: .public) settings and [\(files, privacy: .public)] from Morse"
            )
        }
        guard AppDefaults.launch == .installed else { return [] }
        let dev = NSRunningApplication.runningApplications(withBundleIdentifier: AppIdentity.dev.bundleID)
        return dev.filter { other in
            guard other.terminate() else { return false }
            log.notice(
                "launch: asked Morse Dev (\(other.processIdentifier, privacy: .public)) to quit"
            )
            return true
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
        .commands { MorseCommands(updates: updates) }
        // Room for the weekly summary beside the dictations, while still fitting
        // a 13" MacBook Air (1470x956 points) with the Dock showing.
        .defaultSize(width: 1100, height: 720)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
    }
}

/// Reopening from Finder or Spotlight brings back the main window even when
/// the status item is hidden and there is no Dock icon.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowWillClose(_:)), name: NSWindow.willCloseNotification, object: nil)
    }

    // Hiding, minimizing and switching apps all leave the main window open.
    @objc private func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
            window.identifier?.rawValue.hasPrefix(MainWindow.id) == true
        else { return }
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        model?.localFiles.recheckPhotoAccess()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if let model, model.setupOpen, !AppDefaults.snapshotting {
            model.setupAccess.saveOnQuit(in: AppDefaults.shared)
        }
        guard let model else { return .terminateNow }
        model.meetings.notes.saveProgress()
        model.dictation.quiet?.end()
        Task {
            await model.doing.stop()
            while !(await model.history.flush()) {
                let alert = NSAlert()
                alert.messageText = "Morse couldn’t confirm that history was saved."
                alert.informativeText = "If you quit now, your latest changes may be lost."
                alert.addButton(withTitle: "Retry")
                alert.addButton(withTitle: "Quit Anyway")
                if alert.runModal() == .alertSecondButtonReturn { break }
                model.history.save()
            }
            await model.dictation.quiet?.finish()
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
