import MorseCore
import SwiftUI

/// Settings → Updates: the build you're on, Stable or Beta, and the last check. Picking
/// Stable on a beta can't go back to an older build, so the page says so and links to
/// the stable download.
struct UpdateSettings: View {
    let updates: Updates

    var body: some View {
        let status = updates.status
        VStack(alignment: .leading, spacing: Look.Space.x16) {
            (Text("You’re on ").foregroundStyle(Look.windowHint) + Text(status.version))
                .font(Look.body, tabular: true).textSelection(.enabled)
            if let channel = status.channel {
                VStack(spacing: 0) {
                    Hairline()
                    row(.stable, line: "Tested releases.", selected: channel == .stable)
                    if updates.hasBeta {
                        row(.beta, line: "A new build after most changes. Some break.", selected: channel == .beta)
                    }
                }
                if status.staysOnBeta { note(status) }
                HStack(spacing: Look.Space.x12) {
                    Button("Check Now") { updates.checkNow() }.reviewButton()
                        .disabled(updates.check == .checking)
                    TimelineView(.everyMinute) { context in
                        Text(updates.check.text(now: context.date)).font(Look.callout, tabular: true)
                            .foregroundStyle(Look.windowHint)
                            .accessibilityAddTraits(.updatesFrequently)
                    }
                }
            } else {
                Text("Built on this Mac, so it doesn’t check for updates.").settingsNote()
            }
        }
    }

    private func row(_ channel: UpdateChannel, line: String, selected: Bool) -> some View {
        let label = HStack(spacing: Look.Space.x12) {
            Image(systemName: selected ? "circle.inset.filled" : "circle")
                .font(Look.reading).foregroundStyle(selected ? Look.ink : Look.windowHint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Look.Space.x2) {
                Text(channel.name).font(Look.rowTitle)
                Text(line).font(Look.callout).foregroundStyle(Look.windowHint)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: Look.titleRow)
        .contentShape(.rect)
        return VStack(spacing: 0) {
            if selected {
                label.accessibilityElement(children: .combine).accessibilityAddTraits(.isSelected)
            } else {
                Button {
                    updates.choose(channel)
                } label: {
                    label
                }.buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
            }
            Hairline()
        }
    }

    private func note(_ status: UpdateStatus) -> some View {
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            Text(status.stayNote).font(Look.callout)
            Link("Download Stable", destination: Updates.stableDownload).font(Look.callout)
                .foregroundStyle(Look.windowLink)
                .accessibilityLabel("Download Stable, opens in browser")
        }
        .padding(.horizontal, Look.Space.x12).padding(.vertical, Look.Space.x8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Look.hover, in: .rect(cornerRadius: Look.Radius.md))
        .accessibilityElement(children: .contain)
    }
}
