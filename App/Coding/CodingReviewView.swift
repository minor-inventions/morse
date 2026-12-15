import MorseCore
import MorseModels
import SwiftUI

/// A review starts with a brief, before any project file or account is touched.
struct CodingReviewView: View {
    @Bindable var review: CodingReview
    @State private var forgetting = false
    @State private var testing = false
    @FocusState private var editing: Bool
    @Environment(\.solidAssistantControls) private var solid

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                sidebar
                    .frame(maxWidth: .infinity, minHeight: 542, alignment: .topLeading)
            }
            .frame(width: 224)
            .frame(maxHeight: .infinity, alignment: .top)
            .assistantGlass(in: RoundedRectangle(cornerRadius: 22))
            .padding(12)
            VStack(spacing: 0) {
                Picker("View", selection: $review.section) {
                    ForEach(CodingReview.Section.allCases, id: \.self) { section in
                        Text(section.rawValue).tag(section)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.large)
                .frame(maxWidth: 380)
                .padding(4)
                .assistantGlass(in: Capsule())
                .padding(.top, 16)
                Group {
                    switch review.section {
                    case .brief: brief
                    case .source: ReviewSource(review: review)
                    case .changes: ReviewChanges(review: review)
                    case .tests: ReviewTests(review: review)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.horizontal, 22)
                .padding(.top, 18)
                footer
            }
        }
        .font(Look.body)
        .foregroundStyle(Look.ink)
        .tint(.primary)
        .frame(minWidth: 790, minHeight: 570)
        .background(alignment: .leading) {
            if !solid {
                LinearGradient(
                    colors: [Color.primary.opacity(0.07), .clear], startPoint: .leading, endPoint: .trailing
                )
                .frame(width: 300)
            }
        }
        .background(Look.paper)
        .onAppear { editing = true }
        .onDisappear { review.cancel() }
        .confirmationDialog("Forget all saved coding notes on this Mac?", isPresented: $forgetting) {
            Button("Forget all notes", role: .destructive) { review.forgetNotes() }
        } message: {
            Text("This removes your personal preferences and every project’s saved notes.")
        }
        .confirmationDialog("Run \(review.check?.command ?? "tests")?", isPresented: $testing) {
            Button("Run \(review.check?.command ?? "tests")") { review.runTests() }
        } message: {
            Text(
                "Only run projects you trust. Tests can execute code with your permissions in \(review.project?.path ?? ""). Test output stays here unless you add it to a brief."
            )
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                heading("Project")
                if let project = review.project {
                    Label(project.lastPathComponent, systemImage: "folder")
                        .font(Look.bodyMedium).lineLimit(1).truncationMode(.middle)
                    Text(project.path).font(Look.caption).foregroundStyle(Look.quiet)
                        .lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                }
                Button(review.project == nil ? "Choose project…" : "Change project…", action: review.chooseProject)
                    .disabled(review.locked)
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                heading("File to edit")
                if let source = review.source { fileRow(source) }
                Button(review.source == nil ? "Choose file…" : "Change file…") { review.chooseFile(reference: false) }
                    .disabled(review.project == nil || review.locked)
                if review.source != nil {
                    heading("Read-only context").padding(.top, 12)
                    ForEach(review.references, id: \.file) { file in
                        HStack {
                            fileRow(file)
                            Spacer(minLength: 0)
                            Button {
                                review.removeReference(file)
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless).disabled(review.locked)
                            .accessibilityLabel("Remove \(file.path)")
                        }
                    }
                    if review.references.count < 3 {
                        Button("Add a test or example…") { review.chooseFile(reference: true) }.disabled(review.locked)
                    }
                }
            }
            Spacer(minLength: 4)
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Picker("Provider", selection: $review.provider) {
                    ForEach([ProviderConnection.claudeCode, .codex], id: \.self) { provider in
                        Text(provider.name).tag(provider)
                    }
                }.labelsHidden()
                if review.models.isEmpty {
                    Text(
                        review.provider == .codex
                            ? "Uses your ChatGPT plan and global Codex instructions."
                            : "Uses the CLI’s account. Usage charges may apply."
                    )
                    .font(Look.callout).foregroundStyle(Look.quiet).fixedSize(horizontal: false, vertical: true)
                    Button("Check sign-in", action: review.loadModels)
                } else {
                    Picker("Model", selection: $review.model) {
                        ForEach(review.models) { model in Text(model.name).tag(model.id) }
                    }.labelsHidden().help(review.model)
                    Button("Refresh models", action: review.loadModels).buttonStyle(.link)
                }
            }
            .disabled(review.locked)
        }
        .padding(20)
    }

    private func fileRow(_ file: CodingSource) -> some View {
        Button {
            review.show(file)
        } label: {
            Label(file.file.lastPathComponent, systemImage: "doc.text")
                .lineLimit(1).truncationMode(.middle)
        }.buttonStyle(.link).help(file.path)
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(Look.bodyStrong).accessibilityAddTraits(.isHeader)
    }

    private var brief: some View {
        VStack(alignment: .leading, spacing: 10) {
            PageTitle(title: "What should change?")
            TextEditor(text: $review.brief)
                .focused($editing)
                .lineSpacing(3)
                .font(Look.reading)
                .scrollContentBackground(.hidden)
                .autocorrectionDisabled()
                .disabled(review.locked)
                .accessibilityLabel("Editable coding brief")
                .padding(10)
                .background { Look.surface.clipShape(.rect(cornerRadius: 8)) }
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Look.rule) }
            if review.project != nil {
                HStack(alignment: .firstTextBaseline) {
                    heading("Notes for \(review.provider.name)")
                    Spacer()
                    Button("Remember on this Mac", action: review.saveNotes)
                        .disabled(review.locked || review.savedNotes == review.notes)
                    Menu {
                        Button("Forget all saved notes…", role: .destructive) { forgetting = true }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Manage saved notes")
                    .menuStyle(.borderlessButton).fixedSize().disabled(review.locked)
                }.padding(.top, 4)
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 7) {
                    GridRow {
                        Text("Personal")
                        TextField("Across all projects", text: $review.notes.personal, axis: .vertical)
                    }
                    GridRow {
                        Text("Project")
                        TextField("Only in this folder", text: $review.notes.project, axis: .vertical)
                    }
                }
                .lineLimit(1...3)
                .textFieldStyle(.roundedBorder)
                .disabled(review.locked)
            }
            Text(
                "Check for secrets. \(review.provider.name) gets this brief, both notes and the files you choose. You review each change before applying it. Usage charges may apply."
            )
            .font(Look.callout).foregroundStyle(Look.quiet).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let problem = review.problem {
                Text(problem).foregroundStyle(.red).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            AssistantGlassGroup {
                HStack(spacing: 10) {
                    if let work = review.work {
                        ProgressView().controlSize(.small)
                        Text(work.rawValue)
                        Spacer()
                        Button("Stop", action: review.cancel)
                    } else {
                        if review.undoable != nil { Button("Undo edit", action: review.undo) }
                        Spacer()
                        if review.section == .tests, let check = review.check {
                            Button("Run \(check.command)") { testing = true }.reviewButton(prominent: true)
                        } else if review.proposal != nil {
                            Button(review.applied ? "Start next edit" : "Revise brief") { review.revise() }
                            if review.applied {
                                if review.check != nil { Button("See tests") { review.section = .tests } }
                            } else if review.section == .changes {
                                Button("Apply to file", action: review.apply).reviewButton(prominent: true)
                            } else {
                                Button("Review changes") { review.section = .changes }
                            }
                        } else {
                            if review.source != nil { Button("Reload files") { review.revise() } }
                            if review.section == .brief {
                                Button("Send to \(review.provider.name)", action: review.propose)
                                    .reviewButton(prominent: true).disabled(!review.canSend)
                            } else {
                                Button("Review brief") { review.section = .brief }.reviewButton(prominent: true)
                            }
                        }
                    }
                }
                .reviewButton()
                .controlSize(.large)
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 16)
    }
}
