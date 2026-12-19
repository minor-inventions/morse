import MorseSearch
import MorseSpeech
import SwiftUI

struct FileSetupSheet: View {
    let files: LocalFiles
    let library: LocalLibrary
    @State private var pending: FileSetup?
    @Environment(\.dismiss) private var dismiss
    @State private var draft: FileSetup?
    @State private var failed = false

    var body: some View {
        Group {
            if let draft {
                FileSetupForm(
                    setup: draft, failed: failed, hasModel: library.ready.contains(.appSearch), cancel: { dismiss() }
                ) { selection in
                    if library.ready.contains(.appSearch) || library.active == .appSearch {
                        start(selection)
                    } else {
                        pending = selection
                    }
                }
            } else {
                ProgressView("Finding folders…")
                    .task {
                        var choices = await FileSetup.discover()
                        if files.hasSetup { choices.deselectAll() }
                        if !Task.isCancelled { self.draft = choices }
                    }
            }
        }
        .frame(width: Look.formWidth - Look.pageInset * 2)
        .confirmationDialog(
            "Search by meaning?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            titleVisibility: .visible, presenting: pending
        ) { selection in
            Button("Download and turn on") { start(selection, download: true) }.disabled(library.active != nil)
            Button("Use basic search") { start(selection) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(
                "EmbeddingGemma 2 (\(LocalAsset.appSearch.size)) finds things by description on this Mac. Basic search works by name and keywords."
            )
        }
    }

    private func start(_ selection: FileSetup, download: Bool = false) {
        let appsOnly = selection.count == 0 && !selection.photos
        guard appsOnly ? files.setEnabled(true) : files.start(selection) else { failed = true; return }
        if download { library.download(.appSearch) }
        dismiss()
    }
}

struct FileSetupForm: View {
    @State var setup: FileSetup
    let failed: Bool
    let hasModel: Bool
    let cancel: () -> Void
    let confirm: (FileSetup) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x16) {
            VStack(alignment: .leading, spacing: Look.Space.x6) {
                Text("Search this Mac").font(Look.pageTitle)
                FileSearchNotice()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: Look.Space.x8) {
                    HStack {
                        Text("Search in").font(Look.bodyMedium)
                        Spacer()
                        Button("Add folder…") {
                            pickDirectory(excluding: false) { setup.add($0) }
                        }.settingsLink()
                    }
                    ForEach($setup.folders) { choice in row(choice) }
                    Toggle(isOn: $setup.photos) {
                        Label("Apple Photos", systemImage: "photo.on.rectangle")
                    }.toggleStyle(.checkbox)
                    Hairline()
                    if !setup.projects.isEmpty {
                        Text("Developer projects").font(Look.bodyMedium).padding(.top, Look.Space.x8)
                        ForEach($setup.projects) { choice in row(choice, project: true) }
                    }
                }
                .padding(.trailing, Look.Space.x8)
            }
            .frame(maxHeight: Look.settingsHeight * 0.6)
            if failed || setup.invalid {
                Text("Check that each selected folder is available and try again.").settingsNote()
            }
            HStack(spacing: Look.Space.x8) {
                Text(selectionSummary)
                    .font(Look.callout).foregroundStyle(Look.windowHint)
                Spacer()
                Button("Cancel", action: cancel).morseButton().keyboardShortcut(.cancelAction)
                Button(hasModel ? "Turn on search" : "Continue") { confirm(setup) }
                    .morseButton(primary: true).keyboardShortcut(.defaultAction).disabled(
                        setup.count == 0 && !setup.photos && !hasModel)
            }
        }
        .padding(Look.Space.x24)
        .foregroundStyle(Look.ink)
        .background(Look.paper)
    }

    private var selectionSummary: String {
        if setup.count == 0 { return setup.photos ? "Apple Photos" : hasModel ? "Apps only" : "No locations selected" }
        let label = setup.count == 1 ? "1 folder" : "\(setup.count) folders"
        return label + (setup.photos ? " and Apple Photos" : " selected")
    }

    private func row(_ choice: Binding<FileSetup.Choice>, project: Bool = false) -> some View {
        let folder = choice.wrappedValue.url
        return VStack(spacing: Look.Space.x8) {
            Toggle(isOn: choice.selected) {
                HStack(spacing: Look.Space.x8) {
                    Image(systemName: choice.wrappedValue.symbol)
                        .foregroundStyle(Look.windowHint).frame(width: Look.Space.x20)
                    Text(folder.lastPathComponent).font(Look.body).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    if project {
                        Text((folder.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(1).truncationMode(.middle).font(Look.callout).foregroundStyle(Look.windowHint)
                    }
                }.contentShape(Rectangle())
            }
            .toggleStyle(.checkbox)
            .help(folder.path)
            Hairline()
        }
    }
}

struct FileSearchNotice: View {

    var body: some View {
        HStack(spacing: Look.Space.x8) {
            Text("Search files, photos, video and audio on this Mac.").settingsNote()
            SearchPrivacyLink()
        }
    }
}

struct SearchPrivacyLink: View {
    @State private var showingDetails = false
    var body: some View {
        Button("Privacy & exclusions") { showingDetails = true }
            .settingsLink()
            .font(Look.callout)
            .fixedSize()
            .popover(isPresented: $showingDetails) { FileSearchDetails() }
    }
}

struct FileSearchDetails: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x12) {
            detail(
                "On this Mac",
                "Morse indexes selected folders, projects, document text and screenshot words. Apple Photos needs separate permission. EmbeddingGemma 2 searches images, video frames and recorded sound locally."
            )
            detail(
                "What Morse skips",
                "Hidden photos and videos, Git history, common credentials like .env, dependencies and build caches. Morse won’t download media from iCloud."
            )
            detail(
                "What can leave this Mac",
                "Direct searches stay local. Cloud cleanup can send dictated text to your provider. Other assistant tasks can share your request and a screenshot."
            )
        }
        .frame(width: Look.formWidth / 2)
        .padding(Look.Space.x16)
    }

    private func detail(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            Text(title).font(Look.bodyMedium).accessibilityAddTraits(.isHeader)
            Text(text).settingsNote()
        }
    }
}
