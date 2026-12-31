import AppKit
import MorseDictation
import MorseText
import SwiftUI

/// The word list: what you say, and how it should be written. `words.txt`
/// stays the source of truth: every change reads it, edits it and writes it
/// back, so comments and edits made in a text editor are kept, and the next
/// dictation reads the new list.
struct WordsSettings: View {
    @Environment(SidebarGaze.self) private var gaze
    private let dictionary = AppDefaults.dictionary

    @State private var vocabulary: UserWords.Vocabulary?
    @State private var sample = ""
    @State private var newSaid = ""
    @State private var newWritten = ""
    @State private var problem: String?
    @State private var removed: (entry: WordList.Entry, file: WordFile)?
    @State private var removalError: String?
    @FocusState private var newFocused: WordItem.ID?
    @FocusState private var sampleFocused: Bool

    var body: some View {
        Form {
            Section {
                HStack {
                    let items = SettingsPresentation.word
                    if let index = items.firstIndex(where: { $0.id == .add }) {
                        fields(items[..<index])
                        Button(items[index].label, action: add).morseButton()
                            .frame(width: Look.titleRow)
                            .disabled(!canAdd)
                        fields(items[(index + 1)...])
                    } else {
                        fields(items[...])
                    }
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
                    Button("Undo") { undo(removed.entry, in: removed.file) }.morseButton()
                    Button("Dismiss", systemImage: "xmark") { self.removed = nil }
                        .labelStyle(.iconOnly).help("Dismiss")
                }
                .padding(Look.Space.x12)
                .background(Look.paper2)
            }
        }
        .alert(
            "Couldn’t update \(SettingsPresentation.label(.vocabulary))",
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

    @ViewBuilder private func fields(_ items: ArraySlice<WordItem>) -> some View {
        if !items.isEmpty {
            HStack {
                WordFields(items: items, said: $newSaid, written: $newWritten, field: $newFocused)
            }
            .padding(.horizontal, Look.Space.x6)
            .frame(minHeight: Look.Row.regular)
            .modifier(EditingSurface(focused: false))
        }
    }

    private func reload() {
        vocabulary = dictionary.vocabulary()
    }

    private var canAdd: Bool {
        SettingsPresentation.wordReady(said: newSaid, written: newWritten)
    }

    private func add() {
        guard SettingsPresentation.word.contains(where: { $0.id == .add }), canAdd else { return }
        let entry = WordList.Entry(said: newSaid, written: newWritten.trimmingCharacters(in: .whitespaces))
        problem = save { try $0.add(entry) }
        if problem == nil {
            gaze.learnedWord()
            newSaid = ""
            newWritten = ""
            newFocused = WordFields.editable.first?.id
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
            return SettingsPresentation.duplicate(taken.said)
        } catch is WordDocument.Invalid {
            return SettingsPresentation.label(.invalid)
        } catch {
            return "Couldn't save \(dictionary.words.url.lastPathComponent): \(error.localizedDescription)"
        }
    }

    @discardableResult
    private func remove(_ entry: WordList.Entry, from file: WordFile) -> Bool {
        do {
            try file.update { try $0.remove(said: entry.said) }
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

private typealias WordItem = SettingsPresentation.WordItem

private struct WordFields: View {
    static let editable = SettingsPresentation.word.filter { $0.id != .add }
    let items: ArraySlice<WordItem>
    @Binding var said: String
    @Binding var written: String
    @FocusState.Binding var field: WordItem.ID?

    var body: some View {
        ForEach(items) { item in
            let spoken = item.id == .spoken
            let text = spoken ? $said : $written
            if item.id != items.first?.id {
                Image(systemName: spoken ? "arrow.left" : "arrow.right")
                    .foregroundStyle(Look.windowHint).accessibilityHidden(true)
            }
            TextField(item.label, text: text, prompt: Text(""))
                .fieldPrompt(
                    LocalizedStringKey(item.label), label: spoken ? "What you say" : "How it’s written",
                    when: text.wrappedValue.isEmpty
                )
                .font(spoken ? Look.reading : Look.readingMedium)
                .focused($field, equals: item.id)
                .modifier(RowField(focused: field == item.id))
        }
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
    @FocusState private var field: WordItem.ID?
    /// Saved or removed: this row is about to be replaced, so it mustn't save again.
    @State private var done = false

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            HStack {
                WordFields(
                    items: WordFields.editable[...],
                    said: $said, written: $written, field: $field)
                RemoveButton(word: entry.said) {
                    done = remove()
                }
            }
            .labelsHidden()
            .onSubmit(commit)
            if let error {
                HStack {
                    Text(error).foregroundStyle(Look.danger)
                    Button("Revert", action: revert).morseButton()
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
        guard SettingsPresentation.wordReady(said: edited.said, written: edited.written) else {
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
    private var title: String { SettingsPresentation.label(.remove) + " " + word }

    var body: some View {
        Button(action: action) {
            Image(systemName: "minus.circle")
        }
        .buttonStyle(.borderless)
        .frame(width: 52)
        .foregroundStyle(Look.windowHint)
        .help(title)
        .accessibilityLabel(title)
    }
}
