import MorseShell
import SwiftUI

struct RecoveryActions: View {
    let recovery: Chat.Recovery
    let model: PillPanel.Model

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x8) {
            switch recovery.kind {
            case .reply:
                if model.continuing {
                    Text(model.stopControl?.pending == true ? "Stopping…" : "Continuing…")
                } else {
                    Button("Continue") { model.recover(recovery) }
                        .litInk(.press, else: Look.visualLine)
                        .help("Continue the answer as text only")
                }
            case .edit:
                VStack(alignment: .leading, spacing: Look.Space.x8) {
                    Text("Edit failed. Your drawing is unchanged.")
                    if model.revisionDraft == nil {
                        HStack(spacing: Look.Space.x8) {
                            primary("Retry edit")
                            Button("Edit request") {
                                guard model.recovery == recovery, model.revisionDraft == nil else { return }
                                model.recoveryNotice = nil
                                model.revisionDraft = Chat.RevisionDraft(recovery, editor: &model.editor)
                            }
                            .padding(.horizontal, Look.Space.x12).padding(.vertical, Look.Space.x8)
                            .litGlass(16) { Capsule().fill(Look.capsuleInk.opacity(0.09)) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Look.Space.x12)
                .background(Look.capsuleInk.opacity(0.07), in: RoundedRectangle(cornerRadius: Look.Space.x16))
            case .sent:
                Text("I couldn’t confirm whether Mail sent it.")
                primary("Check Sent").help("Open Sent in Mail to verify. Nothing will be resent.")
            }
            if let notice = model.recoveryNotice { Text(notice).foregroundStyle(Look.capsuleInk.opacity(0.8)) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .font(Look.callout)
        .foregroundStyle(Look.capsuleInk)
        .buttonStyle(.plain)
        .disabled(model.stage.pill != .chat(.ready) || model.stopControl != nil)
    }

    private func primary(_ title: String) -> some View {
        Button(title) { model.recover(recovery) }
            .litInk(.ready, else: Look.capsule)
            .padding(.horizontal, Look.Space.x12).padding(.vertical, Look.Space.x8)
            .litGlass(16, .ready) { Capsule().fill(Look.visualLine) }
    }
}
