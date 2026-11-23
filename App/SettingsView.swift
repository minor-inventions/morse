import KeyboardShortcuts
import MorseSpeech
import SwiftUI

/// Morse's Settings window: a sidebar of sections, like System Settings.
struct SettingsView: View {
    enum Section: String, CaseIterable, Identifiable {
        case shortcuts, speech, words, cleanup
        var id: Self { self }

        var title: String {
            switch self {
            case .shortcuts: "Shortcuts"
            case .speech: "Speech"
            case .words: "Words"
            case .cleanup: "Cleanup"
            }
        }

        var symbol: String {
            switch self {
            case .shortcuts: "keyboard"
            case .speech: "waveform"
            case .words: "character.book.closed"
            case .cleanup: "wand.and.stars"
            }
        }
    }

    let speechModels: SpeechModels
    @AppStorage("settingsSection") private var section = Section.shortcuts

    var body: some View {
        NavigationSplitView {
            List(Section.allCases, selection: Binding($section)) { section in
                Label(section.title, systemImage: section.symbol)
            }
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch section {
                case .shortcuts: ShortcutsSettings()
                case .speech: SpeechModelSettings(models: speechModels)
                case .words:
                    ContentUnavailableView(
                        "Words", systemImage: Section.words.symbol,
                        description: Text("Coming soon: teach Morse names and terms it gets wrong."))
                case .cleanup:
                    ContentUnavailableView(
                        "Cleanup", systemImage: Section.cleanup.symbol,
                        description: Text("Coming soon: tidy up what you said before it's pasted."))
                }
            }
            .navigationTitle(section.title)
        }
        .frame(minWidth: 560, minHeight: 340)
        .background(WindowFrameAutosave(name: "MorseSettings"))
    }
}

/// The current shortcuts. Changing them comes next (#13).
struct ShortcutsSettings: View {
    var body: some View {
        Form {
            LabeledContent("Dictate") {
                Text(KeyboardShortcuts.getShortcut(for: .dictate).map { "Hold \($0.description)" } ?? "Not set")
            }
        }
        .formStyle(.grouped)
    }
}

struct SpeechModelSettings: View {
    let models: SpeechModels

    var body: some View {
        Form {
            Picker("Speech model", selection: choice) {
                ForEach(SpeechModel.all) { model in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.name)
                        Text("\(model.purpose) About \(model.megabytes) MB.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                    .tag(model)
                }
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()

            if let loading = models.loading {
                ModelProgress(loading: loading)
            }
            if let failure = models.failure {
                Text(failure).foregroundStyle(.red)
            }
        }
        .formStyle(.grouped)
    }

    private var choice: Binding<SpeechModel> {
        Binding(get: { models.chosen }, set: { model in Task { await models.choose(model) } })
    }
}

/// A model downloading or loading, shown in Settings and in the popover.
struct ModelProgress: View {
    let loading: SpeechModels.Loading

    var body: some View {
        if loading.progress > 0 && loading.progress < 1 {
            ProgressView(value: loading.progress) {
                Text("Downloading \(loading.model.name): \(Int(loading.progress * 100))%")
            }
        } else {
            ProgressView {
                Text("Loading \(loading.model.name)…")
            }
            .progressViewStyle(.linear)
        }
    }
}

/// Opens Settings in front of whatever app you're in. Morse has no Dock icon,
/// so macOS leaves a newly opened window behind the active app unless Morse
/// activates and orders it front itself.
///
/// It's a plain `Window` scene, not SwiftUI's `Settings` scene: that one makes
/// a fixed-size window, and Settings should be resizable and keep its size.
@MainActor
enum SettingsWindow {
    static let id = "settings"

    static func open(with openWindow: OpenWindowAction) {
        NSApplication.shared.activate()
        openWindow(id: id)
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            guard let window else { return }
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
            NSApplication.shared.activate()
        }
    }

    static var window: NSWindow? {
        NSApp.windows.first { $0.isVisible && $0.identifier?.rawValue.hasPrefix(id) == true }
    }
}
/// Makes the hosting window remember its size and position between openings.
private struct WindowFrameAutosave: NSViewRepresentable {
    let name: String

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async {
            guard let window = view.window, window.frameAutosaveName != name else { return }
            window.setFrameAutosaveName(name)
        }
    }
}
