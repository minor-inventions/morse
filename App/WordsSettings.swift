import AppKit
import MorseCore
import SwiftUI

/// The word list: what you say, and how it should be written. `words.txt`
/// stays the source of truth: every change reads it, edits it and writes it
/// back, so comments and edits made in a text editor are kept, and the next
/// dictation reads the new list.
struct WordsSettings: View {
    var words = AppDefaults.words
    var learned = AppDefaults.learned

    @State private var vocabulary: LearnedWords.Vocabulary?
    @State private var sample = ""
    @State private var newSaid = ""
    @State private var newWritten = ""
    @State private var problem: String?
    @FocusState private var newFocused: Bool
    @FocusState private var sampleFocused: Bool
    @FocusState private var writtenFocused: Bool

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: Look.Space.x12) {
                    TextField("Code spelling", text: $sample, prompt: Text(""))
                        .labelsHidden()
                        .textFieldStyle(.plain)
                        .fieldPrompt("Type the words you’d say", label: "Code spelling", when: sample.isEmpty)
                        .accessibilityHint("Type the words you’d say")
                        .font(Look.reading)
                        .focused($sampleFocused)
                    if let vocabulary, !blank(sample) {
                        Hairline()
                        VStack(alignment: .leading, spacing: Look.Space.x4) {
                            Text("Code spelling").font(Look.callout).foregroundStyle(Look.quiet)
                            Text(verbatim: vocabulary.list.spell(sample))
                                .font(Look.reading.weight(.medium))
                                .foregroundStyle(Look.ink)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                // A raised box to type into, like a composer, on the flat page.
                .padding(Look.Space.x12)
                .modifier(EditingSurface(focused: sampleFocused))
                .padding(.vertical, Look.Space.x4)
            } header: {
                Text("Try a phrase")
            }
            Section {
                ForEach(vocabulary?.words.entries ?? [], id: \.said) { entry in
                    WordRow(
                        entry: entry, save: { save($0, replacing: entry.said) }, remove: { remove(entry, from: words) })
                }
                HStack {
                    TextField("What you say", text: $newSaid, prompt: Text(""))
                        .fieldPrompt("What you say", compact: "Spoken", when: newSaid.isEmpty)
                        .focused($newFocused)
                        .modifier(RowField(focused: newFocused))
                    Image(systemName: "arrow.right").foregroundStyle(Look.quiet).accessibilityHidden(true)
                    TextField("How it's written", text: $newWritten, prompt: Text(""))
                        .fieldPrompt("How it's written", compact: "Written", when: newWritten.isEmpty)
                        .focused($writtenFocused)
                        .modifier(RowField(focused: writtenFocused))
                    Button("Add", action: add)
                        .frame(width: 52)
                        .disabled(blank(newSaid) || blank(newWritten))
                }
                .labelsHidden()
                .onSubmit(add)
            } header: {
                Text("Your words")
            }
            if let fixes = vocabulary?.learned.entries, !fixes.isEmpty {
                Section {
                    ForEach(fixes, id: \.said) { entry in
                        HStack {
                            Text(entry.said)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "arrow.right").foregroundStyle(Look.quiet).accessibilityHidden(true)
                            Text(entry.written)
                                .fontWeight(.medium)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            RemoveButton { forget(entry) }
                        }
                        .textSelection(.enabled)
                    }
                } header: {
                    Text("Learned")
                }
            }
            if let problem {
                Text(problem).foregroundStyle(Look.danger)
            }
        }
        .formStyle(.hairline)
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
                .accessibilityLabel("What you say")
                .modifier(RowField(focused: field == .said))
            Image(systemName: "arrow.right").foregroundStyle(Look.quiet).accessibilityHidden(true)
            TextField("How it's written", text: $written).fontWeight(.medium).focused($field, equals: .written)
                .accessibilityLabel("How it's written")
                .modifier(RowField(focused: field == .written))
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
        .frame(width: 52)
        .foregroundStyle(Look.quiet)
        .help("Remove")
        .accessibilityLabel("Remove")
    }
}
