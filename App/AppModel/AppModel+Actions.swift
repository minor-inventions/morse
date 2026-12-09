import AppKit
import Foundation
import MorseAgent
import MorseModels
import MorseVoice

/// What the assistant's first actions do on this Mac (ADR 0043): open an app, start a timer,
/// open a web search in the browser. All through `NSWorkspace` and Morse's own sound and voice:
/// no Accessibility, no prompt, nothing typed into another app.
extension AppModel {
    /// Whether this brain may act (ADR 0038 call 2): `ActionGate`, with the hidden switch.
    var assistantMayAct: Bool {
        ActionGate.allows(
            cloud: assistant.brain == .cloud, model: assistant.cloudModel,
            switchOn: AppDefaults.shared.bool(forKey: ActionGate.switchKey))
    }

    /// The Mac side of the actions.
    var macActions: MacActions { MacActions(model: self) }

    struct MacActions: MorseAgent.MacActions {
        weak var model: AppModel?

        /// Where apps are installed, searched one level deep (and Utilities).
        static let folders: [URL] = {
            let manager = FileManager.default
            var folders = [
                "/Applications", "/Applications/Utilities", "/System/Applications",
                "/System/Applications/Utilities",
            ].map { URL(fileURLWithPath: $0) }
            folders += manager.urls(for: .applicationDirectory, in: .userDomainMask)
            return folders
        }()

        /// Every installed app, by name.
        static func installed() -> [String: URL] {
            var apps: [String: URL] = [:]
            for folder in folders {
                let items =
                    (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
                for item in items where item.pathExtension == "app" {
                    let name = item.deletingPathExtension().lastPathComponent
                    if apps[name] == nil { apps[name] = item }
                }
            }
            // The Finder lives with the system's own parts, which aren't searched.
            apps["Finder"] = apps["Finder"] ?? URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
            return apps
        }

        func openApp(named name: String) async -> String? {
            let apps = Self.installed()
            guard let match = OpenAppCapability.match(name, in: Array(apps.keys)), let url = apps[match] else {
                return nil
            }
            do {
                _ = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
                return match
            } catch {
                return nil
            }
        }

        func startTimer(seconds: Int, label: String?) async -> Bool {
            guard let model else { return false }
            await model.startTimer(seconds: seconds, label: label)
            return true
        }

        /// Exa with the saved key, or nil without one. Counts only in the log.
        func searchWeb(_ query: String) async throws -> [ExaSearch.Result]? {
            guard let search = await model?.assistant.makeWebSearch() else { return nil }
            let results = try await search.search(query)
            await model?.log.info("assistant: web search, \(results.count, privacy: .public) results")
            return results
        }

        func openInBrowser(_ url: URL) async -> Bool {
            await MainActor.run { NSWorkspace.shared.open(url) }
        }
    }

    /// A timer, kept in memory: when it's up Morse plays a chime and says so, unless it's
    /// mid-answer, when the chime alone plays. Quitting drops it.
    func startTimer(seconds: Int, label: String?) {
        let line = label.map { "Your \($0) timer is done." } ?? "Your \(TimerCapability.spoken(seconds)) timer is done."
        let voice = voice
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self else { return }
            for _ in 0..<3 {
                NSSound(named: "Glass")?.play()
                try? await Task.sleep(for: .milliseconds(700))
            }
            guard phase == .idle else { return }
            let speaker = Speaker()
            do {
                for try await audio in voice.stream(line) { try await speaker.play(audio, started: {}) }
            } catch {}
            await speaker.drain()
        }
        log.info("assistant: timer started, \(seconds, privacy: .public) s")
    }
}
