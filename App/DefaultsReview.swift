import MorseModels
import MorseSpeech
import SwiftUI

/// One review for a direct selection or a set of recommended changes. Capture the
/// actual models before drawing checkboxes so a refresh can never change the deal.
struct DefaultsReview: View {
    let model: AppModel
    let item: ProviderItem
    var single: ProviderChoice?
    /// The page's side margin. The scroll area spans the page so its bar rides the window's
    /// edge; the review keeps the settings column's width inside it.
    var inset: CGFloat = 0
    private var settings: ProviderSettings { model.providers }
    private var navigation: SettingsNavigation { MainWindow.settings }
    @State private var proposals: [SelectionReview]?
    @State private var effort: ThinkingEffort?
    @State private var excluded: Set<ProviderTask> = []
    @State private var issue: String?
    @State private var reload = 0

    private var plan: ModelPlan {
        ModelPlan(
            (proposals ?? []).map(\.choice), excluding: excluded,
            voiceOnStart: model.assistant.isOn ? nil : model.assistant.localVoice, ready: { model.ready($0) })
    }

    var body: some View {
        if item.cloud == .chatGPT && settings.profile(item)?.status != .ready {
            ScrollView {
                ChatGPTAccountField(model: model, item: item, show: navigation.connected)
                    .modifier(PageColumn(inset: inset))
            }
        } else {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: Look.Space.x16) {
                        details
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, Look.Space.x16)
                    .modifier(PageColumn(inset: inset))
                }
                if let proposals, !proposals.isEmpty, issue == nil {
                    VStack(spacing: 0) {
                        Hairline()
                        HStack(spacing: Look.Space.x12) {
                            Spacer(minLength: 0)
                            Button("Cancel") { navigation.back() }.morseButton().keyboardShortcut(.cancelAction)
                            Button(single.map { "Use for " + $0.task.rawValue } ?? "Apply defaults") { apply() }
                                .morseButton(primary: true)
                                .disabled(plan.selected.isEmpty || !plan.downloads.isEmpty)
                        }
                        .padding(.vertical, Look.Space.x16)
                    }
                    .modifier(PageColumn(inset: inset))
                }
            }
        }
    }

    @ViewBuilder private var details: some View {
        HStack(spacing: Look.Space.x8) {
            ProviderMark(item: item)
            Text(settings.title(item)).font(Look.rowTitle)
            if item.cloud == .chatGPT {
                Spacer()
                Link("Manage usage", destination: planUsage).font(Look.callout).settingsLink().fixedSize()
            }
        }
        .task(id: reload) { await load() }
        if let issue {
            Text(issue).settingsNote()
            Button("Review again") {
                self.issue = nil; reload += 1
            }.morseButton()
        } else if let proposals {
            if proposals.isEmpty {
                Text("All supported tasks already use these defaults.").settingsNote()
                Button("Back to Settings") { navigation.show() }.morseButton()
            } else {
                changes(proposals)
                if let choice = proposedAssistant, !excluded.contains(.assistant) {
                    EffortPicker(choice: choice, effort: $effort)
                }
                ForEach(plan.downloads, id: \.self) { asset in
                    ModelLine(title: asset.name, detail: model.detail(for: asset)) {
                        DownloadControl(model: model, asset: asset)
                    }
                }
                notes
            }
        } else {
            ProgressView("Checking available models…").controlSize(.small)
        }
    }

    private func changes(_ rows: [SelectionReview]) -> some View {
        VStack(spacing: 0) {
            Hairline()
            ForEach(rows, id: \.choice.task) { row in
                let task = row.choice.task
                HStack(spacing: Look.Space.x12) {
                    if single == nil {
                        Toggle(
                            task.rawValue,
                            isOn: Binding(
                                get: { !excluded.contains(task) },
                                set: { value in
                                    if value { excluded.remove(task) } else { excluded.insert(task) }
                                })
                        ).toggleStyle(.checkbox).fixedSize()
                    } else {
                        Text(task.rawValue).font(Look.rowTitle)
                    }
                    Spacer(minLength: 0)
                    Text(before(row)).foregroundStyle(Look.windowHint).font(Look.callout)
                        .lineLimit(2).truncationMode(.middle)
                    Image(systemName: "chevron.right").font(Look.caption).foregroundStyle(Look.windowHint)
                    Text(settings.label(row.choice)).lineLimit(2).truncationMode(.middle)
                }
                .frame(minHeight: Look.titleRow)
                Hairline()
            }
        }
    }

    private func before(_ row: SelectionReview) -> String {
        let old = row.previous
        return old.item == item ? settings.label(old) : settings.title(old.item)
    }

    @ViewBuilder private var notes: some View {
        if single == nil && item.cloud == .chatGPT {
            Text("Speech to text and Voice stay as they are.").settingsNote()
        }
        if !plan.selected.isEmpty && item == .onDevice { Text("These tasks run on this Mac.").settingsNote() }
        ForEach(proposals ?? [], id: \.choice.task) { row in
            if !excluded.contains(row.choice.task) && !row.message.isEmpty { Text(row.message).settingsNote() }
        }
        if let voice = plan.automaticVoice {
            Text("Morse will download \(voice.name) (\(voice.size)) for spoken answers.").settingsNote()
        }
    }

    private var proposedAssistant: ModelSelection? {
        for proposal in proposals ?? [] {
            if case .assistant(let choice) = proposal.choice { return choice }
        }
        return nil
    }

    private func load() async {
        proposals = nil
        excluded = []
        if single == nil, let source = settings.connection(item),
            item.cloud == .chatGPT,
            settings.catalogs[source] == nil || reload > 0
        {
            guard !AppDefaults.snapshotting else { return }
            do { try await settings.load(source) } catch {
                if !Task.isCancelled {
                    issue = settings.problem(item) ?? "Couldn’t load models. Check your connection."
                }
                return
            }
        }
        guard !Task.isCancelled else { return }
        let options = offered
        guard !options.isEmpty else { issue = "There are no compatible models for this account."; return }
        proposals = options.filter { model.current($0.task) != $0 }.map { SelectionReview($0, model: model) }
        effort = proposedAssistant.flatMap { settings.assistant.effort(for: $0) }
    }

    private var offered: [ProviderChoice] {
        single.map { [$0] } ?? settings.recommended(from: item)
    }

    private func apply() {
        let current = offered
        guard let changes = plan.validated(using: settings), let proposals, changes.allSatisfy(current.contains),
            changes.allSatisfy({ proposals.contains(SelectionReview($0, model: model)) })
        else {
            issue = "The settings, account or available models changed. Review your choices again."
            return
        }
        for choice in changes {
            guard model.apply(choice) else {
                issue = "Couldn’t apply \(choice.task.rawValue). Check the provider in Settings."
                return
            }
        }
        if let choice = proposedAssistant, changes.contains(.assistant(choice)) {
            settings.assistant.setEffort(effort, for: choice)
        }
        AccessibilityNotification.Announcement("Updated " + changes.map(\.task.rawValue).joined(separator: ", "))
            .post()
        navigation.finish()
    }
}
