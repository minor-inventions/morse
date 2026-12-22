import MorseShell
import SwiftUI

/// Settings → Updates: the build you're on, the selected channel, and the last check. Picking
/// Stable on a beta can't go back to an older build, so the page says so and links to
/// the stable download.
struct UpdateSettings: View {
    let updates: Updates
    @State private var playing = false
    @State private var taps = 0
    @State private var previousTap = ContinuousClock.now

    var body: some View {
        let status = updates.status
        VStack(alignment: .leading, spacing: Look.Space.x16) {
            HStack(spacing: Look.Space.x12) {
                Button {
                    let now = ContinuousClock.now
                    taps = now - previousTap < .milliseconds(600) ? taps + 1 : 1
                    previousTap = now
                    if taps == 5 {
                        taps = 0
                        playing = true
                    }
                } label: {
                    LivingIcon()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Play with Morse")
                .accessibilityAction { playing = true }
                .popover(isPresented: $playing) { CompanionPlayground() }
                (Text("You’re on ").foregroundStyle(Look.windowHint) + Text(status.version))
                    .font(Look.body, tabular: true).textSelection(.enabled)
            }
            if let channel = status.channel {
                VStack(spacing: 0) {
                    Hairline()
                    row(.stable, line: "Tested releases.", selected: channel == .stable)
                    if updates.hasBeta {
                        row(.beta, line: "A new build after most changes. Some break.", selected: channel == .beta)
                    }
                    if updates.hasDevelopment {
                        row(
                            .development,
                            line: "Experimental builds for developers. Switching back won’t downgrade Morse.",
                            selected: channel == .development)
                    }
                }
                if status.staysOnBeta { note(status) }
                HStack(spacing: Look.Space.x12) {
                    Button("Check Now") { updates.checkNow() }.morseButton()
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
        .onChange(of: updates.check) { _, check in announce(check.text()) }
        .onChange(of: status.staysOnBeta) { _, stays in if stays { announce(status.stayNote) } }
    }

    private func announce(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }

    /// Channel rows are buttons, so Tab reaches the chosen one too; VoiceOver reads it as selected.
    private func row(_ channel: UpdateChannel, line: String, selected: Bool) -> some View {
        VStack(spacing: 0) {
            Button {
                updates.choose(channel)
            } label: {
                RadioLabel(title: channel.name, detail: line, selected: selected)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(selected ? .isSelected : [])
            Hairline()
        }
    }

    private func note(_ status: UpdateStatus) -> some View {
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            Text(status.stayNote).font(Look.callout)
            Link("Download Stable", destination: Updates.stableDownload).font(Look.callout)
                .foregroundStyle(Look.windowLink).underline()
                .accessibilityLabel("Download Stable, opens in browser")
        }
        .padding(.horizontal, Look.Space.x12).padding(.vertical, Look.Space.x8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Look.paper2, in: .rect(cornerRadius: Look.Radius.md))
        .accessibilityElement(children: .contain)
    }
}
