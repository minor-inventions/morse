import MorseDictation
import MorseMacPaste
import MorseModels
import MorseShell
import MorseSpeech
import SwiftUI

struct ClaudePolishSheet: View {
    let model: AppModel
    let entry: RecentDictations.Entry
    @Environment(\.dismiss) private var dismiss
    @State private var running = false
    @State private var result: String?
    @State private var errorMessage: String?
    @State private var revision: Int?

    private var available: Bool {
        !entry.isAssistant && model.recent.entries.contains(entry)
            && model.providers.claudePolishModel != nil && revision == model.assistant.selectionRevision
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x16) {
            Text("Polish with Claude").font(Look.pageTitle)
            if let choice = model.assistant.selection, model.providers.claudePolishModel != nil {
                let name = model.providers.label(.assistant(choice))
                Text(
                    "Send only this dictation to Claude Code (\(name)). This uses your Claude account. Your original stays in history."
                ).settingsNote()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: Look.Space.x12) {
                    Text("Original").font(Look.groupLabel)
                    Text(verbatim: entry.text).textSelection(.enabled)
                    if let result {
                        Hairline()
                        Text(result == entry.text ? "No changes needed" : "Polished").font(Look.groupLabel)
                        if result != entry.text { Text(verbatim: result).textSelection(.enabled) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if let errorMessage { Text(errorMessage).settingsNote() }
            HStack {
                if running { ProgressView().controlSize(.small); Text("Polishing…") }
                Spacer()
                Button(result == nil ? "Cancel" : "Close") { dismiss() }.morseButton().keyboardShortcut(.cancelAction)
                if let result {
                    Button("Copy") {
                        if Inserter.copy(result) { dismiss() } else { errorMessage = "Couldn’t copy. Try again." }
                    }.morseButton(primary: true).keyboardShortcut(.defaultAction)
                } else {
                    Button("Send to Claude") { running = true }.morseButton(primary: true).disabled(
                        running || !available)
                }
            }
        }
        .padding(Look.Space.x24)
        .frame(width: 520, height: 400)
        .onAppear { revision = model.assistant.selectionRevision }
        .onChange(of: available) { _, valid in if !valid { dismiss() } }
        .task(id: running) {
            guard running, available, let revision else { return }
            defer { running = false }
            errorMessage = nil
            do {
                result = try await model.providers.polishDictation(entry.text, revision: revision)
            } catch CleanupError.changedMeaning {
                errorMessage = "Claude may have changed a number, negation or code. Your original is unchanged."
            } catch {
                errorMessage = "Couldn’t polish this dictation. Check Claude Code in Assistant settings and try again."
            }
        }
    }
}
