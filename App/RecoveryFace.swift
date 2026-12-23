import MorseDictation
import MorseShell
import SwiftUI

struct PasteKey: View {
    var body: some View {
        Text("⌘V").font(Look.bodyMedium)
            .padding(.horizontal, Look.Space.x6).padding(.vertical, Look.Space.x4)
            .litGlass(Look.Radius.sm, .press) {
                RoundedRectangle(cornerRadius: Look.Radius.sm).fill(Look.capsuleInk.opacity(0.14))
            }
            .accessibilityLabel("Press Command V to paste")
    }
}

/// The bottom edge stays fixed as the pill grows to make room for a fix.
struct RecoveryFace: View {
    let problem: Problem
    let model: PillPanel.Model

    var body: some View {
        let notice = PillRecovery(problem, hold: model.holdKey, tap: model.key)
        let guided = notice.action != nil
        HStack(alignment: guided ? .top : .center, spacing: Look.Space.x12) {
            DesktopCompanion(state: .awake, reduced: model.reduceOverride)
                .padding(.top, guided ? Look.Space.x4 : 0)
            VStack(alignment: .leading, spacing: Look.Space.x4) {
                Text(verbatim: notice.title).font(Look.readingMedium).lineLimit(2)
                if let detail = notice.detail {
                    Text(verbatim: detail).font(Look.callout)
                        .foregroundStyle(Look.capsuleInk.opacity(0.84))
                        .lineLimit(3)
                }
                if guided {
                    Button(action: model.fix) {
                        Text("Open Settings").font(Look.bodyMedium)
                            .litInk(.press, .trouble, else: Look.capsule)
                            .padding(.horizontal, Look.Space.x12)
                            .frame(height: 28)
                            .litGlass(14, .press, .trouble) { Capsule().fill(Look.capsuleInk) }
                            .contentShape(Capsule())
                    }
                    .padding(.top, Look.Space.x4)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if notice.pasteHint { PasteKey() }
            Button(action: model.dismiss) {
                Image(systemName: "xmark").font(Look.callout)
                    .frame(width: 24, height: 24).contentShape(Circle())
            }
            .accessibilityLabel("Dismiss")
        }
        .buttonStyle(.plain)
        .foregroundStyle(Look.capsuleInk)
        .padding(.leading, Look.Space.x16)
        .padding(.trailing, Look.Space.x12)
        .padding(.vertical, guided ? Look.Space.x12 : Look.Space.x8)
        .frame(minHeight: 42)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
    }
}
