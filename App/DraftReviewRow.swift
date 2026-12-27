import MorseDo
import SwiftUI

struct DraftReviewRow: View {
    let review: SendReview
    let model: PillPanel.Model
    @State private var settled = false

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x12) {
            Text("Send this draft in \(review.draft.app)?")
                .font(Look.bodyMedium)
            Text(verbatim: review.draft.summary)
                .font(Look.reading)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Look.Space.x12) {
                Button("Keep Draft") { model.decideSend(review.id, false) }
                    .buttonStyle(.bordered)
                Button {
                    model.decideSend(review.id, true)
                } label: {
                    Label("Send", systemImage: "paperplane.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!settled || model.hearingReview || !model.draft.isEmpty)
            }
            .controlSize(.large)
            Text(model.hearingReview ? "Listening…" : "Or say or type “send it”.")
                .font(Look.detailLabel)
                .foregroundStyle(.secondary)
        }
        .foregroundStyle(Look.capsuleInk)
        .task {
            // A click meant for the preceding typing chip mustn't send.
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            settled = true
        }
    }
}
