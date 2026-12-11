import AppKit
import MorseCore
import SwiftUI

/// The word list: what you say, and how it should be written. `words.txt`
/// stays the source of truth: every change reads it, edits it and writes it
/// back, so comments and edits made in a text editor are kept, and the next
/// dictation reads the new list.
struct WordsSettings: View {
    var words = Self.snapshotFile(WordFile.standard.url).map(WordFile.init) ?? .standard
    var learned = Self.snapshotFile(LearnedWords.standard.url).map(LearnedWords.init) ?? .standard

    @State private var vocabulary: LearnedWords.Vocabulary?
    @State private var sample = ""
    @State private var newSaid = ""
    @State private var newWritten = ""
    @State private var problem: String?
    @FocusState private var newFocused: Bool

    var body: some View {
        Form {
            Section("Try a phrase") {
                TextField("Local spelling", text: $sample, prompt: Text("Type the words you’d say"))
                if let vocabulary, !blank(sample) {
                    Text(verbatim: vocabulary.list.spell(sample))
                        .foregroundStyle(Look.ink)
                        .textSelection(.enabled)
                }
            }
            Section("Your words") {
                ForEach(vocabulary?.words.entries ?? [], id: \.said) { entry in
                    WordRow(
                        entry: entry, save: { save($0, replacing: entry.said) }, remove: { remove(entry, from: words) })
                }
                HStack {
                    TextField("What you say", text: $newSaid, prompt: Text("What you say"))
                        .focused($newFocused)
                    Image(systemName: "arrow.right").foregroundStyle(.secondary)
                    TextField("How it's written", text: $newWritten, prompt: Text("How it's written"))
                    Button("Add", action: add)
                        .disabled(blank(newSaid) || blank(newWritten))
                }
                .labelsHidden()
                .onSubmit(add)
            }
            if let fixes = vocabulary?.learned.entries, !fixes.isEmpty {
                Section("Learned") {
                    ForEach(fixes, id: \.said) { entry in
                        HStack {
                            Text(entry.said)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "arrow.right").foregroundStyle(.secondary)
                            Text(entry.written)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            RemoveButton { forget(entry) }
                        }
                        .textSelection(.enabled)
                    }
                }
            }
            if let problem {
                Text(problem).foregroundStyle(.red)
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: reload)
        .onDisappear { sample = "" }
        // Pick up edits made in a text editor, and fixes learned while Settings was open.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in reload() }
    }

    private func reload() {
        vocabulary = learned.vocabulary(words: words)
    }

    private func add() {
        guard !blank(newSaid), !blank(newWritten) else { return }
        let entry = WordList.Entry(said: newSaid, written: newWritten.trimmingCharacters(in: .whitespaces))
        if save(with: { try $0.add(entry) }) {
            newSaid = ""
            newWritten = ""
            newFocused = true
        }
    }

    /// Whether it was saved.
    private func save(_ entry: WordList.Entry, replacing said: String) -> Bool {
        save { try $0.set(entry, replacing: said) }
    }

    private func save(with change: (inout WordDocument) throws -> Void) -> Bool {
        do {
            // A first word gets the file with its how-to comments.
            try words.createIfMissing()
            try words.update(change)
            problem = nil
            reload()
            return true
        } catch let taken as WordDocument.Taken {
            problem = "\"\(taken.said)\" is already in your words."
        } catch is WordDocument.Invalid {
            problem = "What you say can't contain an arrow or start with \"# \"."
        } catch {
            problem = "Couldn't save \(words.url.lastPathComponent): \(error.localizedDescription)"
        }
        return false
    }

    private func remove(_ entry: WordList.Entry, from file: WordFile) {
        do {
            try file.update { $0.remove(said: entry.said) }
            problem = nil
        } catch {
            problem = "Couldn't save \(file.url.lastPathComponent): \(error.localizedDescription)"
        }
        reload()
    }

    private func forget(_ entry: WordList.Entry) {
        do {
            try learned.forget(heard: entry.said)
            problem = nil
        } catch {
            problem = "Couldn't save \(learned.url.lastPathComponent): \(error.localizedDescription)"
        }
        reload()
    }

    private func blank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Debug builds: `MORSE_SNAPSHOT_WORDS=<folder>` reads and writes the word
    /// files there instead, so screenshots never show your own words.
    private static func snapshotFile(_ standard: URL) -> URL? {
        #if DEBUG
            if let folder = ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_WORDS"] {
                return URL(fileURLWithPath: folder).appendingPathComponent(standard.lastPathComponent)
            }
        #endif
        return nil
    }
}

/// One of your words, edited in place. A change is saved on Return or when
/// you click away; one that can't be saved goes back to what it was.
private struct WordRow: View {
    let entry: WordList.Entry
    let save: (WordList.Entry) -> Bool
    let remove: () -> Void
    @State private var said = ""
    @State private var written = ""
    @FocusState private var field: Field?
    /// Saved or removed: this row is about to be replaced, so it mustn't save again.
    @State private var done = false

    private enum Field { case said, written }

    var body: some View {
        HStack {
            TextField("What you say", text: $said).focused($field, equals: .said)
            Image(systemName: "arrow.right").foregroundStyle(.secondary)
            TextField("How it's written", text: $written).focused($field, equals: .written)
            RemoveButton {
                done = true
                remove()
            }
        }
        .labelsHidden()
        .onSubmit(commit)
        // Tabbing between the two fields doesn't save; leaving the row does.
        .onChange(of: field) { _, field in
            if field == nil { commit() }
        }
        .onAppear(perform: revert)
        .onChange(of: entry) { revert() }
        // Closing Settings or switching section mid-edit still saves.
        .onDisappear(perform: commit)
    }

    private func commit() {
        guard !done else { return }
        let edited = WordList.Entry(said: said, written: written.trimmingCharacters(in: .whitespaces))
        guard edited != entry else { return revert() }
        guard !edited.said.isEmpty, !edited.written.isEmpty, save(edited) else { return revert() }
        done = true
    }

    private func revert() {
        said = entry.said
        written = entry.written
        done = false
    }
}

private struct RemoveButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "minus.circle")
        }
        .buttonStyle(.borderless)
        .help("Remove")
        .accessibilityLabel("Remove")
    }
}
