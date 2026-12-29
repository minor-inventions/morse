import AppKit
import MorseCore
import MorseMeetings
import MorseModels
import MorseShell
import MorseSpeech
import SwiftUI

/// Meeting notes in the app: the notes themselves, and the panel that offers to take them.
@MainActor
final class MeetingDesk {
    let notes: Meetings
    private var panel: NSPanel?
    private var following = false
    /// Shows the Meetings page. Only a view can open a window, so `OpensSettings` sets it.
    var openPage: () -> Void = {}

    struct NoSpeechModel: LocalizedError {
        var errorDescription: String? { "No speech model is loaded." }
    }

    init(speech: SpeechModels, providers: ProviderSettings) {
        let root =
            AppDefaults.launch.acceptsInput
            ? AppIdentity.current.folder
            : FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        notes = Meetings(
            library: MeetingLibrary(root: root.appending(path: "Meetings")), defaults: AppDefaults.shared,
            transcribe: { samples in
                guard let engine = await speech.engine else { throw NoSpeechModel() }
                return try await engine.transcribe(samples)
            },
            engine: { providers.meetingEngine })
    }

    /// A speech model loaded, at launch or later: look out for calls, and finish what a quit left.
    func ready() {
        guard AppDefaults.launch.acceptsInput, ProcessInfo.processInfo.environment["MORSE_LIVE_TEST"] != "1" else {
            return
        }
        notes.start()
        notes.resume()
        guard !following else { return }
        following = true
        followPanel()
    }

    func toggle() {
        if notes.recording != nil { return notes.stop() }
        Task { await notes.record() }
    }

    private func openNotice() {
        notes.shown = notes.notice?.meeting
        notes.dismissNotice()
        openPage()
    }

    private func followPanel() {
        withObservationTracking {
            showPanel(notes.offer != nil || notes.recording != nil || notes.starting || notes.notice != nil)
        } onChange: { [weak self] in
            Task { @MainActor in self?.followPanel() }
        }
    }

    private func showPanel(_ shown: Bool) {
        guard shown else {
            panel?.orderOut(nil)
            return
        }
        let panel = panel ?? makePanel()
        self.panel = panel
        guard !panel.isVisible, let screen = NSScreen.main else { return }
        let area = screen.visibleFrame
        panel.setFrameTopLeftPoint(
            CGPoint(x: area.maxX - panel.frame.width - Look.Space.x16, y: area.maxY - Look.Space.x12))
        panel.orderFrontRegardless()
    }

    func makePanel() -> NSPanel {
        let panel = PlaceWindow(size: .zero)
        let host = NSHostingView(rootView: MeetingPanelView(notes: notes) { [weak self] in self?.openNotice() })
        host.sizingOptions = [.preferredContentSize, .intrinsicContentSize]
        panel.contentView = host
        panel.setContentSize(host.fittingSize)
        panel.ignoresMouseEvents = false
        panel.isMovableByWindowBackground = true
        // Out of older captures. From macOS 15 a shared whole screen can still show it.
        panel.sharingType = .none
        return panel
    }
}

/// "Zoom call", "Take notes?", then how long it's been and a way to stop, then the notes.
struct MeetingPanelView: View {
    let notes: Meetings
    let open: () -> Void

    var body: some View {
        HStack(spacing: Look.Space.x12) {
            if let meeting = notes.recording {
                Circle().fill(Look.recording).frame(width: Look.Space.x8, height: Look.Space.x8)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Look.Space.x2) {
                    Text(notes.noting ? "Say your note" : notes.muted ? "You’re muted" : "Taking notes").font(
                        Look.bodyStrong
                    )
                    .lineLimit(1)
                    Text(meeting.started, style: .timer).font(Look.callout, tabular: true).foregroundStyle(Look.quiet)
                }
                Spacer(minLength: Look.Space.x12)
                if notes.noting {
                    Button("Done") { notes.endNote() }.morseButton(primary: true)
                } else {
                    if notes.muted { Button("Add a note") { notes.startNote() }.morseButton() }
                    Button("Stop") { notes.stop() }.morseButton(primary: true)
                }
            } else if notes.offer == nil, !notes.starting, let notice = notes.notice {
                VStack(alignment: .leading, spacing: Look.Space.x2) {
                    Text(Self.words(notice.state)).font(Look.bodyStrong)
                    if let title = notes.all.first(where: { $0.id == notice.meeting })?.title {
                        Text(title).font(Look.callout).foregroundStyle(Look.quiet)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: Look.Space.x12)
                Button("Dismiss") { notes.dismissNotice() }.morseButton()
                if notice.state != .writing { Button("Open", action: open).morseButton(primary: true) }
            } else {
                VStack(alignment: .leading, spacing: Look.Space.x2) {
                    Text(offer).font(Look.bodyStrong)
                    Text(notes.starting ? "Starting…" : "Take notes?").font(Look.callout).foregroundStyle(Look.quiet)
                }
                .lineLimit(1)
                Spacer(minLength: Look.Space.x12)
                Button("Not now") { notes.dismissOffer() }.morseButton()
                Button("Take notes") { Task { await notes.record() } }.morseButton(primary: true)
            }
        }
        .disabled(notes.starting)
        .font(Look.body)
        .foregroundStyle(Look.ink)
        .padding(Look.Space.x12)
        .frame(width: 380)
        .background(Look.sheet, in: .rect(cornerRadius: Look.Radius.md))
        .overlay { RoundedRectangle(cornerRadius: Look.Radius.md).strokeBorder(Look.rule) }
    }

    private static func words(_ state: Meetings.Notice.State) -> String {
        switch state {
        case .writing: "Writing your notes…"
        case .ready: "Notes ready"
        case .failed: "Couldn’t write your notes"
        }
    }

    private var offer: String {
        let platform = notes.offer.flatMap { MeetingPlatform.named($0.platform) }
        return platform.map { "\($0.name) call" } ?? "Meeting notes"
    }
}
