import MorseMeetings
import MorseModels
import MorseShell
import SwiftUI

/// Who wrote a meeting's notes, and having another model write them again.
struct MeetingWriterRow: View {
    static let pickerTitle = "Write these notes again with"
    let model: AppModel
    let meeting: Meeting
    let notes: Meetings
    let visit: SummaryVisit
    private var settings: ProviderSettings { model.providers }

    var body: some View {
        let question = settings.summaryQuestion(for: meeting, in: notes)
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            HStack(spacing: Look.Space.x12) {
                if let name = notes.rewriting[meeting.id]?.name {
                    ProgressView().controlSize(.small)
                    Text("Writing with \(name)…")
                    Button("Cancel") { notes.cancelRewrite(meeting.id) }.morseButton()
                } else {
                    if meeting.notes != nil, let writer = meeting.writtenBy { Text("Written by \(writer)") }
                    picker
                }
            }
            if let problem = notes.rewriteProblem[meeting.id] {
                Text(problem + (meeting.notes == nil ? "" : " Your notes are unchanged."))
                    .foregroundStyle(Look.warning)
            } else if let fallback = meeting.fallback {
                Text(fallback.sentence)
            }
            if let offer = visit.offer(for: question) {
                SummaryOfferCard(offer: offer) {
                    accept(offer)
                } decline: {
                    settings.declineSummaryOffer()
                }
                .padding(.top, Look.Space.x12)
            }
        }
        .font(Look.callout).foregroundStyle(Look.quiet)
        .fixedSize(horizontal: false, vertical: true)
        .task(id: question) { await visit.look(into: question, settings, loading: !AppDefaults.snapshotting) }
        .onChange(of: notes.rewriteProblem[meeting.id]) { _, problem in
            if let problem { AccessibilityNotification.Announcement(problem).post() }
        }
    }

    @ViewBuilder private var picker: some View {
        let options = settings.rewriteWriters
        if !options.isEmpty {
            PaperPicker(
                title: Self.pickerTitle, rows: options.map { .choice(id: $0.id, name: $0.title) }, current: nil,
                search: PaperSearch(prompt: "Search models", noun: "models"),
                note: options.contains { $0.provider != nil }
                    ? "Choosing a provider’s model sends it this meeting’s text, including people’s words, names and which lines you emphasized. Audio and private notes stay on this Mac."
                    : nil
            ) { pick in
                if case .choice(let id) = pick, let writer = settings.rewriteWriters.first(where: { $0.id == id }) {
                    rewrite(with: writer)
                }
            } label: { open in
                PaperTrigger(open: open) {
                    HStack(spacing: Look.Space.x6) {
                        Text(meeting.notes == nil ? "Write with…" : "Write again with…").underline()
                        Image(systemName: "chevron.down").font(Look.caption)
                    }.foregroundStyle(Look.windowLink)
                }
            }
            .accessibilityLabel(Self.pickerTitle)
        }
    }

    private func accept(_ offer: SummaryOffer) {
        switch settings.accept(offer, for: meeting.id, in: notes) {
        case .rewriting(let task): announce(task)
        case .keeping: AccessibilityNotification.Announcement("Updated Meeting summaries").post()
        case nil: break
        }
    }

    private func rewrite(with writer: NotesWriter) {
        if let task = notes.rewrite(meeting.id, with: writer) { announce(task) }
    }

    private func announce(_ task: Task<Void, Never>) {
        Task {
            await task.value
            guard !task.isCancelled, notes.rewriteProblem[meeting.id] == nil else { return }
            AccessibilityNotification.Announcement("Notes updated").post()
        }
    }
}

/// One quiet question about who writes summaries, with what saying yes sends.
private struct SummaryOfferCard: View {
    let offer: SummaryOffer
    let accept: () -> Void
    let decline: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x8) {
            Text(offer.title).font(Look.rowTitle).accessibilityAddTraits(.isHeader)
            // Other people's words: never small print.
            Text(offer.text).font(Look.body)
            HStack(spacing: Look.Space.x8) {
                Button(offer.accept, action: accept).morseButton()
                Button(offer.decline, action: decline).morseButton()
            }
            .padding(.top, Look.Space.x4)
        }
        .foregroundStyle(Look.ink)
        .fixedSize(horizontal: false, vertical: true)
        .padding(Look.Space.x16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Look.hover, in: .rect(cornerRadius: Look.Radius.md))
        .accessibilityElement(children: .contain)
    }
}
