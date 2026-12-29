import MorseShell
import SwiftUI

/// Settings → Assistant → Memory: what Morse keeps about you and for how long.
struct MemorySettings: View {
    @Bindable var model: AppModel
    @State private var new = ""
    @State private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x16) {
            HStack {
                Text("Keep chats").font(Look.rowTitle)
                Spacer(minLength: Look.Space.x8)
                PaperPicker(
                    title: "Keep chats",
                    rows: [.choice(id: "30", name: "30 days"), .choice(id: "7", name: "7 days")],
                    current: model.history.keepsChatsForAWeek ? "7" : "30", edge: .trailing
                ) { pick in
                    if case .choice(let id) = pick { model.history.keepsChatsForAWeek = id == "7" }
                } label: { open in
                    PaperTrigger(open: open) {
                        HStack(spacing: Look.Space.x6) {
                            Text(model.history.keepsChatsForAWeek ? "7 days" : "30 days").font(Look.bodyMedium)
                            Image(systemName: "chevron.down").font(Look.caption)
                        }
                    }
                }
                .accessibilityLabel("Keep chats")
            }
            .disabled(!model.keepHistory)
            Text(
                model.keepHistory
                    ? "Chats stay on this Mac. Dictations are always deleted after 7 days."
                    : "History is off, so chats go when you quit Morse and nothing is remembered."
            ).settingsNote()
            Hairline()
            Toggle(isOn: $model.rememberAboutYou) {
                Text("Remember things about me").font(Look.rowTitle).frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .disabled(!model.keepHistory)
            Text(
                "Morse keeps short facts you mention in chat, such as your name or how you like answers. Health, money and other private topics only when you ask. The list goes to your assistant’s model when you ask it something. Dictations are never used."
            ).settingsNote()
            if model.keepHistory { list }
        }
        .confirmationDialog("Forget everything about you?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Forget everything", role: .destructive) { model.forgetEverything() }
        } message: {
            Text("This deletes the list. Your chats stay.")
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: Look.Space.x8) {
            ForEach(model.aboutYou.facts) { fact in
                FactRow(text: fact.text) { model.editMemory(fact.id, to: $0) }
            }
            if model.aboutYou.facts.count < AboutYou.most {
                TextField("Add something Morse should know", text: $new)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { if model.addMemory(new) { new = "" } }
            } else {
                Text("The list is full. Delete something to make room.").settingsNote()
            }
            if !model.aboutYou.facts.isEmpty {
                Button("Forget everything…", role: .destructive) { confirming = true }.settingsLink()
            }
        }
        .opacity(model.rememberAboutYou ? 1 : 0.5)
    }
}

private struct FactRow: View {
    let text: String
    let save: (String) -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: Look.Space.x8) {
            TextField("Fact", text: $draft)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(commit)
                .onChange(of: focused) { if !focused { commit() } }
                .onChange(of: text, initial: true) { draft = text }
            Button {
                save("")
            } label: {
                Image(systemName: "xmark").foregroundStyle(Look.quiet)
                    .frame(minWidth: Look.hitTarget, minHeight: Look.Row.compact)
            }
            .buttonStyle(.plain).help("Forget this").accessibilityLabel("Forget \(text)")
        }
    }

    private func commit() {
        guard draft != text else { return }
        // Only the ✕ deletes. An emptied field goes back to what it said.
        if draft.allSatisfy(\.isWhitespace) { draft = text } else { save(draft) }
    }
}
