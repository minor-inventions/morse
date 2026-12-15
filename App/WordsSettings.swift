import AppKit
import MorseCore
import SwiftUI

/// The word list: what you say, and how it should be written. `words.txt`
/// stays the source of truth: every change reads it, edits it and writes it
/// back, so comments and edits made in a text editor are kept, and the next
/// dictation reads the new list.
struct WordsSettings: View {
    private let dictionary = AppDefaults.dictionary

    @State private var vocabulary: UserWords.Vocabulary?
    @State private var sample = ""
    @State private var newSaid = ""
    @State private var newWritten = ""
    @State private var problem: String?
    @State private var removed: (entry: WordList.Entry, file: WordFile)?
    @State private var removalError: String?
    @FocusState private var newFocused: Bool
    @FocusState private var sampleFocused: Bool
    @FocusState private var writtenFocused: Bool

    var body: some View {
        Form {
            Section {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: Look.Space.x4) {
                        Text("You say").font(Look.detailLabel).foregroundStyle(Look.windowHint)
                            .padding(.leading, Look.Space.x6)
                        TextField("What you say", text: $newSaid, prompt: Text(""))
                            .fieldPrompt("use state", label: "What you say", when: newSaid.isEmpty)
                            .font(Look.reading)
                            .focused($newFocused)
                            .modifier(RowField(focused: newFocused))
                    }
                    Image(systemName: "arrow.right").foregroundStyle(Look.windowHint).accessibilityHidden(true)
                        .frame(minHeight: Look.Row.compact)
                    VStack(alignment: .leading, spacing: Look.Space.x4) {
                        Text("Write").font(Look.detailLabel).foregroundStyle(Look.windowHint)
                            .padding(.leading, Look.Space.x6)
                        TextField("How it's written", text: $newWritten, prompt: Text(""))
                            .fieldPrompt("useState", label: "How it’s written", when: newWritten.isEmpty)
                            .font(Look.readingMedium)
                            .focused($writtenFocused)
                            .modifier(RowField(focused: writtenFocused))
                    }
                    Button("Add", action: add)
                        .frame(width: 52)
                        .disabled(blank(newSaid) || blank(newWritten))
                }
                .labelsHidden()
                .onSubmit(add)
                if let problem { Text(problem).foregroundStyle(Look.danger) }
            } header: {
                Text("Add a word")
            }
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
                            Text("Code spelling").font(Look.callout).foregroundStyle(Look.windowHint)
                            Text(verbatim: vocabulary.list.spell(sample))
                                .font(Look.readingMedium)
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
            if vocabulary?.words.entries.isEmpty == false {
                Section {
                    ForEach(vocabulary?.words.entries ?? [], id: \.said) { entry in
                        WordRow(
                            entry: entry, save: { save($0, replacing: entry.said) },
                            remove: { remove(entry, from: dictionary.words) })
                    }
                } header: {
                    Text("Your words")
                }
            }
            if let fixes = vocabulary?.learned.entries, !fixes.isEmpty {
                Section {
                    ForEach(fixes, id: \.said) { entry in
                        HStack {
                            Text(entry.said).font(Look.reading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "arrow.right").foregroundStyle(Look.windowHint).accessibilityHidden(true)
                            Text(entry.written)
                                .font(Look.readingMedium)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            RemoveButton(word: entry.said) { remove(entry, from: dictionary.learned) }
                        }
                        .textSelection(.enabled)
                    }
                } header: {
                    Text("Learned")
                }
            }
        }
        .formStyle(.hairline)
        .safeAreaInset(edge: .bottom) {
            if let removed {
                HStack {
                    Text("Removed “\(removed.entry.said)”").lineLimit(1)
                    Spacer()
                    Button("Undo") { undo(removed.entry, in: removed.file) }
                    Button("Dismiss", systemImage: "xmark") { self.removed = nil }
                        .labelStyle(.iconOnly).help("Dismiss")
                }
                .padding(Look.Space.x12)
                .background(Look.paper2)
            }
        }
        .alert(
            "Couldn’t update Dictionary",
            isPresented: Binding(
                get: { removalError != nil }, set: { if !$0 { removalError = nil } }
            )
        ) {
            Button("OK") {}
        } message: {
            Text(removalError ?? "")
        }
        .onAppear(perform: reload)
        .onDisappear { sample = "" }
        // Pick up edits made in a text editor, and fixes learned while Settings was open.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in reload() }
    }

    private func reload() {
        vocabulary = dictionary.vocabulary()
    }

    private func add() {
        guard !blank(newSaid), !blank(newWritten) else { return }
        let entry = WordList.Entry(said: newSaid, written: newWritten.trimmingCharacters(in: .whitespaces))
        problem = save { try $0.add(entry) }
        if problem == nil {
            newSaid = ""
            newWritten = ""
            newFocused = true
        }
    }

    private func save(_ entry: WordList.Entry, replacing said: String) -> String? {
        save { try $0.set(entry, replacing: said) }
    }

    private func save(with change: (inout WordDocument) throws -> Void) -> String? {
        do {
            // A first word gets the file with its how-to comments.
            try dictionary.words.createIfMissing()
            try dictionary.words.update(change)
            reload()
            return nil
        } catch let taken as WordDocument.Taken {
            return "\"\(taken.said)\" is already in your words."
        } catch is WordDocument.Invalid {
            return "What you say can't contain an arrow or start with \"# \"."
        } catch {
            return "Couldn't save \(dictionary.words.url.lastPathComponent): \(error.localizedDescription)"
        }
    }

    @discardableResult
    private func remove(_ entry: WordList.Entry, from file: WordFile) -> Bool {
        do {
            try file.update { $0.remove(said: entry.said) }
            removed = (entry, file)
            reload()
            return true
        } catch {
            removalError = error.localizedDescription
            return false
        }
    }

    private func undo(_ entry: WordList.Entry, in file: WordFile) {
        do {
            try file.update { try $0.add(entry) }
            removed = nil
            reload()
        } catch is WordDocument.Taken {
            removalError = "That phrase already has a spelling. Undo would replace it."
        } catch {
            removalError = error.localizedDescription
        }
    }

    private func blank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

/// One of your words, edited in place. A change is saved on Return or when
/// you click away; failed edits stay visible until corrected or reverted.
private struct WordRow: View {
    let entry: WordList.Entry
    let save: (WordList.Entry) -> String?
    let remove: () -> Bool
    @State private var error: String?
    @State private var said = ""
    @State private var written = ""
    @FocusState private var field: Field?
    /// Saved or removed: this row is about to be replaced, so it mustn't save again.
    @State private var done = false

    private enum Field { case said, written }

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            HStack {
                TextField("What you say", text: $said).font(Look.reading).focused($field, equals: .said)
                    .accessibilityLabel("What you say")
                    .modifier(RowField(focused: field == .said))
                Image(systemName: "arrow.right").foregroundStyle(Look.windowHint).accessibilityHidden(true)
                TextField("How it's written", text: $written).font(Look.readingMedium).focused(
                    $field, equals: .written
                )
                .accessibilityLabel("How it's written")
                .modifier(RowField(focused: field == .written))
                RemoveButton(word: entry.said) {
                    done = remove()
                }
            }
            .labelsHidden()
            .onSubmit(commit)
            if let error {
                HStack {
                    Text(error).foregroundStyle(Look.danger)
                    Button("Revert", action: revert)
                }
            }
        }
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
        guard !edited.said.isEmpty, !edited.written.isEmpty else {
            error = "Fill in both fields."
            return
        }
        error = save(edited)
        done = error == nil
    }

    private func revert() {
        error = nil
        said = entry.said
        written = entry.written
        done = false
    }
}

private struct RemoveButton: View {
    let word: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "minus.circle")
        }
        .buttonStyle(.borderless)
        .frame(width: 52)
        .foregroundStyle(Look.windowHint)
        .help("Remove \(word)")
        .accessibilityLabel("Remove \(word)")
    }
}
