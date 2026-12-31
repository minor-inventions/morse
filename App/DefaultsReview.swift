import MorseModels
import MorseShell
import MorseSpeech
import SwiftUI

/// One review for a direct selection or a set of recommended changes. Capture the
/// actual models before drawing checkboxes so a refresh can never change the deal.
struct DefaultsReview: View {
    #if DEBUG
        /// Ticks Meeting summaries, for snapshots.
        static let snapshotTick = Notification.Name("MorseDefaultsReviewSnapshotTick")
    #endif
    let model: AppModel
    let item: ProviderItem
    var single: ProviderChoice?
    /// The page's side margin. The scroll area spans the page so its bar rides the window's
    /// edge; the review keeps the settings column's width inside it.
    var inset: CGFloat = 0
    private var settings: ProviderSettings { model.providers }
    private var navigation: SettingsNavigation { MainWindow.settings }
    @State private var proposals: [SelectionReview]?
    /// The boxes the user has changed. A reload keeps them.
    @State private var ticks: [ProviderTask: Bool] = [:]
    @State private var issue: String?
    @State private var unlisted = false
    @State private var reload = 0

    private var plan: ModelPlan {
        ModelPlan(
            (proposals ?? []).map(\.choice), ticks: single.map { [$0.task: true] } ?? ticks,
            ready: { model.ready($0) })
    }

    var body: some View {
        if item.isChatGPT && settings.profile(item)?.status != .ready {
            ScrollView {
                ChatGPTAccountField(model: model, item: item) {
                    navigation.connected($0, known: $1, settings: settings)
                }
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
                            Button(confirmation) { apply() }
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

    private func ticked(_ task: ProviderTask) -> Bool { plan.selected.contains { $0.task == task } }

    private var confirmation: String {
        if let single { return "Use for " + single.task.rawValue }
        return item == .onDevice ? "Apply defaults" : "Use " + item.name
    }

    @ViewBuilder private var details: some View {
        HStack(spacing: Look.Space.x8) {
            ProviderMark(item: item)
            Text(settings.title(item)).font(Look.rowTitle)
            if item.isChatGPT {
                Spacer()
                Link("Manage usage", destination: planUsage).font(Look.callout).settingsLink().fixedSize()
            }
        }
        .task(id: reload) { await load() }
        #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: Self.snapshotTick)) { _ in ticks[.summaries] = true }
        #endif
        if let issue {
            Text(issue).settingsNote()
            Button("Review again") {
                self.issue = nil; reload += 1
            }.morseButton()
        } else if let proposals {
            if proposals.isEmpty {
                Text("Morse’s recommended models are already in use.").settingsNote()
                Button("Back to " + navigation.previous) { navigation.back() }.morseButton()
            } else {
                changes(proposals)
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
                            task == .cleanup ? "Dictation cleanup" : task.rawValue,
                            isOn: Binding(
                                get: { ticked(task) },
                                set: { ticks[task] = $0 })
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
        // The same model from another account would read as no change.
        return old.item == item || old == .summary(.onThisMac) ? settings.label(old) : settings.title(old.item)
    }

    @ViewBuilder private var notes: some View {
        if unlisted, settings.recommendsSummaries(item) {
            HStack(alignment: .firstTextBaseline, spacing: Look.Space.x12) {
                Text("Morse couldn’t load this account’s models, so it can’t offer one for meeting summaries yet.")
                    .settingsNote()
                Button("Try again") { reload += 1 }.settingsLink().fixedSize()
            }
        }
        if single == nil && item.isChatGPT {
            Text("Speech to text stays as it is.").settingsNote()
        }
        if item == .onDevice, let note = plan.localNote(hasWriter: !settings.localWriters.isEmpty) {
            Text(note).settingsNote()
        }
        ForEach(proposals ?? [], id: \.choice.task) { row in
            if ticked(row.choice.task) && !row.message.isEmpty {
                if row.choice.task == .summaries {
                    // Other people's words: never small print.
                    Text(row.message).font(Look.body).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(row.message).settingsNote()
                }
            }
        }
    }

    private func load() async {
        proposals = nil
        unlisted = false
        if single == nil, let source = settings.connection(item),
            settings.catalogs[source] == nil || reload > 0
        {
            do {
                // A snapshot asks for nothing, so it shows what a failure does.
                if AppDefaults.snapshotting { throw URLError(.notConnectedToInternet) }
                try await settings.load(source)
            } catch {
                guard !Task.isCancelled else { return }
                // A key still sets up cleanup without its list. A rejected one recommends nothing.
                guard !settings.recommended(from: item).isEmpty else {
                    issue = settings.problem(item) ?? "Couldn’t load models. Check your connection."
                    return
                }
                unlisted = true
            }
        }
        guard !Task.isCancelled else { return }
        let options = offered
        guard !options.isEmpty else { issue = "There are no compatible models for this account."; return }
        proposals = options.filter { model.current($0.task) != $0 }.map { SelectionReview($0, model: model) }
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
        AccessibilityNotification.Announcement("Updated " + changes.map(\.task.rawValue).joined(separator: ", "))
            .post()
        navigation.finish()
    }
}
