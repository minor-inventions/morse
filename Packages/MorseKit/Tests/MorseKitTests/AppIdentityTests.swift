import Foundation
import MorseCore
import Testing

/// Builds made on a Mac are "Morse Dev" (`fyi.savi.morse.dev`), downloads are "Morse"
/// (`fyi.savi.morse`). macOS keeps privacy grants per bundle id and signature, so each needs
/// its own id, and with it its own settings, Keychain items and folder.
@Suite("Morse and Morse Dev")
struct AppIdentityTests {
    @Test("The app's bundle id decides; tools follow Morse Dev once it has run")
    func which() {
        #expect(AppIdentity.of(bundleID: "fyi.savi.morse", devHasRun: true) == .release)
        #expect(AppIdentity.of(bundleID: "fyi.savi.morse.dev", devHasRun: false) == .dev)
        #expect(AppIdentity.of(bundleID: nil, devHasRun: false) == .release)
        #expect(AppIdentity.of(bundleID: "scratch.morse", devHasRun: false, appBundle: true) == .dev)
        #expect(AppIdentity.of(bundleID: nil, devHasRun: true) == .dev)
        #expect(AppIdentity.of(bundleID: "com.apple.dt.xctest.tool", devHasRun: true) == .dev)
    }

    @Test("Each keeps its own Keychain service and folder")
    func separate() {
        #expect(AppIdentity.release.keychainService == "fyi.savi.morse.cleanup")
        #expect(AppIdentity.dev.keychainService == "fyi.savi.morse.dev.cleanup")
        #expect(AppIdentity.release.folder.lastPathComponent == "Morse")
        #expect(AppIdentity.dev.folder.lastPathComponent == "Morse Dev")
        #expect(AppIdentity.dev.name == "Morse Dev" && AppIdentity.release.name == "Morse")
    }

    @Test("Only the downloaded app can retire Dev. Dev only takes keys on its own.")
    func priority() {
        let release = AppIdentity.release.bundleID
        let dev = AppIdentity.dev.bundleID
        #expect(AppLaunch(bundleID: release, testingBuild: false, snapshot: false, releaseRunning: true) == .installed)
        #expect(AppLaunch(bundleID: release, testingBuild: true, snapshot: false, releaseRunning: false) == .refused)
        for testing in [true, false] {
            #expect(
                AppLaunch(bundleID: dev, testingBuild: testing, snapshot: false, releaseRunning: false) == .standalone)
            #expect(
                AppLaunch(bundleID: dev, testingBuild: testing, snapshot: false, releaseRunning: true) == .companion)
            for id in ["scratch.morse", nil] {
                #expect(
                    AppLaunch(bundleID: id, testingBuild: testing, snapshot: false, releaseRunning: false) == .companion
                )
            }
        }
        #expect(AppLaunch.installed.acceptsInput)
        #expect(AppLaunch.standalone.acceptsInput)
        #expect(!AppLaunch.companion.acceptsInput)
        #expect(!AppLaunch.companion.showsPill)
    }

    @Test("Capture draws the pill but never takes input, even alone or in a scratch build")
    func snapshots() {
        for id in [AppIdentity.dev.bundleID, "scratch.morse", nil] {
            for running in [false, true] {
                let mode = AppLaunch(bundleID: id, testingBuild: true, snapshot: true, releaseRunning: running)
                #expect(mode.showsPill)
                #expect(!mode.acceptsInput)
            }
        }
    }

    private let optIn = ["MORSE_IMPORT_RELEASE": "1"]

    @Test("A normal Dev launch leaves installed data alone and allows a later import")
    func importRequiresConsent() throws {
        let (defaults, suite) = try fresh()
        defer { defaults.removePersistentDomain(forName: suite) }
        let (from, to) = try folders()
        defer { try? FileManager.default.removeItem(at: from.deletingLastPathComponent()) }
        try Data("[]".utf8).write(to: from.appending(path: "history.json"))
        var reads = 0
        func preferences() -> [String: Any] {
            reads += 1
            return ["testSetting": true]
        }
        for environment in [[:], ["MORSE_IMPORT_RELEASE": "0"]] {
            let result = AppIdentity.dev.adoptRelease(
                preferences(), into: defaults, environment: environment, from: from, to: to)
            #expect(result == nil)
        }
        #expect(reads == 0)
        #expect(defaults.object(forKey: "testSetting") == nil)
        #expect(!FileManager.default.fileExists(atPath: to.appending(path: "history.json").path))
        let imported = AppIdentity.dev.adoptRelease(
            preferences(), into: defaults, environment: optIn, from: from, to: to)
        #expect(reads == 1)
        #expect(imported == .init(settings: 1, files: ["history.json"]))
    }

    @Test("Morse Dev imports Morse's settings, history and words once when requested")
    func adopts() throws {
        let (defaults, suite) = try fresh()
        defer { defaults.removePersistentDomain(forName: suite) }
        let (from, to) = try folders()
        defer { try? FileManager.default.removeItem(at: from.deletingLastPathComponent()) }
        try Data("[]".utf8).write(to: from.appending(path: "history.json"))
        try Data("Kubernetes\n".utf8).write(to: from.appending(path: "words.txt"))
        let release: [String: Any] = [
            "dictateKeys": Data("leftOption".utf8), "cleanupEnabled": true,
            "SULastCheckTime": Date(), "SUEnableAutomaticChecks": true, "askedForAccessibility": true,
        ]

        let first = AppIdentity.dev.adoptRelease(
            release, into: defaults, environment: optIn, skipping: ["askedForAccessibility"], from: from, to: to)
        #expect(first == .init(settings: 2, files: ["history.json", "words.txt"]))
        #expect(defaults.bool(forKey: "cleanupEnabled"))
        #expect(defaults.data(forKey: "dictateKeys") == Data("leftOption".utf8))
        // Sparkle's bookkeeping is the release copy's own.
        #expect(defaults.object(forKey: "SULastCheckTime") == nil)
        // Morse Dev needs its own Accessibility switch, so its first paste opens the page.
        #expect(defaults.object(forKey: "askedForAccessibility") == nil)
        #expect(try String(contentsOf: to.appending(path: "words.txt"), encoding: .utf8) == "Kubernetes\n")
        let mode = try FileManager.default.attributesOfItem(atPath: to.path)[.posixPermissions] as? Int
        #expect(mode == 0o700)

        // A later change in Morse never overwrites Morse Dev's own.
        defaults.set(false, forKey: "cleanupEnabled")
        let again = AppIdentity.dev.adoptRelease(release, into: defaults, environment: optIn, from: from, to: to)
        #expect(again == nil)
        #expect(!defaults.bool(forKey: "cleanupEnabled"))
    }

    @Test("Settings Morse Dev already has, and files it already has, stay its own")
    func keepsOwn() throws {
        let (defaults, suite) = try fresh()
        defer { defaults.removePersistentDomain(forName: suite) }
        let (from, to) = try folders()
        defer { try? FileManager.default.removeItem(at: from.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: to, withIntermediateDirectories: true)
        try Data("mine\n".utf8).write(to: to.appending(path: "words.txt"))
        try Data("theirs\n".utf8).write(to: from.appending(path: "words.txt"))
        defaults.set("onDevice", forKey: "assistantBrain")

        let done = AppIdentity.dev.adoptRelease(
            ["assistantBrain": "cloud", "cleanupEnabled": true], into: defaults, environment: optIn, from: from, to: to)
        #expect(done == .init(settings: 1, files: []))
        #expect(defaults.string(forKey: "assistantBrain") == "onDevice")
        #expect(try String(contentsOf: to.appending(path: "words.txt"), encoding: .utf8) == "mine\n")
    }

    @Test("Morse itself, and a Mac that never had Morse, copy nothing")
    func nothingToAdopt() throws {
        let (defaults, suite) = try fresh()
        defer { defaults.removePersistentDomain(forName: suite) }
        let (from, to) = try folders()
        defer { try? FileManager.default.removeItem(at: from.deletingLastPathComponent()) }
        #expect(
            AppIdentity.release.adoptRelease(["a": 1], into: defaults, environment: optIn, from: from, to: to) == nil)
        #expect(defaults.object(forKey: "a") == nil)
        let none = AppIdentity.dev.adoptRelease(nil, into: defaults, environment: optIn, from: from, to: to)
        #expect(none == .init(settings: 0, files: []))
        // Marked done: a Morse installed later doesn't pour into a Morse Dev already in use.
        #expect(AppIdentity.dev.adoptRelease(["a": 1], into: defaults, environment: optIn, from: from, to: to) == nil)
    }

    private func fresh() throws -> (UserDefaults, String) {
        let suite = "fyi.savi.morse.tests-\(UUID().uuidString)"
        return (try #require(UserDefaults(suiteName: suite)), suite)
    }

    private func folders() throws -> (URL, URL) {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let from = root.appending(path: "Morse")
        try FileManager.default.createDirectory(at: from, withIntermediateDirectories: true)
        return (from, root.appending(path: "Morse Dev"))
    }
}
