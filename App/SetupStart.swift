import MorseMeetings
import MorseShell
import SwiftUI

struct SetupStart: View {
    enum Path { case welcome, meetings, assistant }
    let model: AppModel
    let path: Path
    let dictate: () -> Void
    @State private var selection = 0
    @State private var ask = false
    @State private var keepAutomatic = false
    @State private var meetingStep = Setup.MeetingStep.preference
    @State private var tapped = false
    @State private var answered = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage(MainWindow.pageKey, store: AppDefaults.shared) private var destination = MainView.Page.home

    private var revisiting: Bool { MainWindow.settings.presentingSetup }
    private var meetings: Bool { path == .meetings || (path == .welcome && selection == 1) }
    private var assistant: Bool { path == .assistant || (path == .welcome && selection == 2) }
    private var title: String {
        switch path {
        case .welcome: "What would you like to try?"
        case .meetings:
            switch meetingStep {
            case .preference: "How should notes start?"
            case .consent: "Before recording"
            case .practice: "Try meeting notes"
            case .recording: "Watch the red dot"
            case .notes: "Your notes are ready"
            }
        case .assistant: "Ask Morse"
        }
    }

    var body: some View {
        GeometryReader { box in
            let narrow = box.size.width < 760
            let layout = narrow ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
            ScrollView {
                layout {
                    VStack(alignment: .leading, spacing: 0) {
                        if path == .welcome && revisiting {
                            Button {
                                model.setupOpen = false
                            } label: {
                                Label("Back to Settings", systemImage: "chevron.left")
                            }.buttonStyle(.plain).keyboardShortcut("[", modifiers: .command)
                        } else if path == .welcome {
                            HStack {
                                SetupCompanion(page: .welcome, listening: false, levels: [], small: true).frame(
                                    width: 38)
                                Text("Morse").font(Look.setupButton)
                            }
                        } else {
                            Button {
                                if let previous = meetingStep.back {
                                    meetingStep = previous
                                } else if answered {
                                    answered = false
                                } else {
                                    model.setupStart = .welcome
                                }
                            } label: {
                                Label(meetings ? "Meeting notes" : "Assistant", systemImage: "chevron.left")
                            }.buttonStyle(.plain).keyboardShortcut("[", modifiers: .command)
                        }
                        Text(title).font(Look.setupTitle(narrow)).tracking(-1)
                            .fixedSize(horizontal: false, vertical: true).padding(.top, narrow ? 20 : 40)
                            .accessibilityAddTraits(.isHeader)
                        VStack(spacing: 6) {
                            switch path {
                            case .welcome:
                                row("Dictate text", "waveform", 0)
                                row("Take meeting notes", "calendar", 1)
                                row("Ask Morse", "bubble.left.and.bubble.right", 2)
                            case .meetings:
                                if meetingStep != .preference {
                                    Text(meetingDetail).font(Look.setupBody).foregroundStyle(Look.windowHint)
                                        .fixedSize(horizontal: false, vertical: true).frame(
                                            maxWidth: .infinity, alignment: .leading)
                                } else {
                                    row("Start manually", "cursorarrow", 0)
                                    row("Ask when a call starts", "bubble.left", 1, "Zoom, Google Meet or Teams.")
                                    if model.meetings.notes.automatic && model.meetings.notes.watching {
                                        row("Keep automatic recording", "record.circle", 2)
                                    }
                                }
                            case .assistant:
                                row("Split a bill", "receipt", 0)
                                row("Plan a weekend", "map", 1)
                            }
                        }.padding(.top, Look.SetupStyle.sectionGap)
                        Spacer(minLength: 32)
                        HStack {
                            Button(actionTitle, action: advance).buttonStyle(SetupCapsule())
                            Spacer()
                            if !revisiting || path != .welcome {
                                Button(revisiting ? "Back to Settings" : "Set up later") { model.setupOpen = false }
                                    .buttonStyle(.plain).foregroundStyle(Look.windowHint)
                            }
                        }
                    }.padding(.horizontal, narrow ? 28 : 40).padding(.top, 54).padding(.bottom, 32)
                        .frame(width: narrow ? nil : max(368, box.size.width * 0.46))
                    if !narrow || path != .welcome {
                        VStack(spacing: 24) {
                            SetupCompanion(
                                page: tapped || answered || meetingStep == .notes ? .draft : .welcome, listening: false,
                                levels: [], small: true
                            )
                            .frame(width: 96).scaleEffect(tapped && !reduced ? 1.12 : 1)
                            preview
                        }.padding(20).frame(
                            maxWidth: .infinity, minHeight: narrow ? 265 : box.size.height, maxHeight: .infinity
                        )
                        .background(SetupLandscape(violet: meetings))
                    }
                }.frame(minHeight: box.size.height)
            }.scrollBounceBehavior(.basedOnSize)
        }
        .animation(reduced ? nil : .easeOut(duration: 0.22), value: selection)
        .animation(reduced ? nil : .easeOut(duration: 0.22), value: meetingStep)
        .animation(reduced ? nil : .easeOut(duration: 0.2), value: answered)
        .animation(reduced ? nil : .spring(duration: 0.32), value: tapped)
        .task(id: tapped) {
            guard tapped else { return }
            do { try await Task.sleep(for: .milliseconds(620)) } catch { return }
            tapped = false
        }
        #if DEBUG
            .onChange(of: model.snapshotStart, initial: true) { _, name in
                guard AppDefaults.snapshotting else { return }
                ask = name == "offer"
                answered = name == "answer"
                meetingStep =
                    [
                        "consent": Setup.MeetingStep.consent, "practiceCall": .practice,
                        "recording": .recording, "notes": .notes,
                    ][name] ?? .preference
            }
        #endif
        .onAppear {
            guard !AppDefaults.snapshotting else { return }
            ask = model.meetings.notes.watching && !model.meetings.notes.automatic
            keepAutomatic = model.meetings.notes.watching && model.meetings.notes.automatic
        }
    }

    private func row(_ label: String, _ icon: String, _ index: Int, _ detail: String? = nil) -> some View {
        let chosen = path == .meetings ? (keepAutomatic ? 2 : ask ? 1 : 0) == index : selection == index
        return Button {
            if path == .meetings { ask = index == 1; keepAutomatic = index == 2 } else { selection = index }
            tapped = false
            answered = false
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).font(Look.SetupStyle.optionIcon).frame(width: 24)
                VStack(alignment: .leading, spacing: 4) {
                    Text(label).font(Look.setupButton)
                    if let detail { Text(detail).font(Look.reading).foregroundStyle(Look.windowHint) }
                }
                Spacer()
                if chosen { Image(systemName: "checkmark").foregroundStyle(Look.windowHint) }
            }.padding(.horizontal, 16).frame(minHeight: path == .meetings ? 68 : 60)
                .background(
                    Look.ink.opacity(chosen ? 0.07 : 0),
                    in: RoundedRectangle(cornerRadius: Look.SetupStyle.optionRadius)
                )
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(chosen ? .isSelected : [])
    }

    @ViewBuilder private var preview: some View {
        if meetingStep != .preference {
            VStack(alignment: .leading, spacing: Look.SetupStyle.contentGap) {
                HStack {
                    Image(systemName: "calendar")
                    Text("Cabin weekend").font(Look.setupButton)
                    Spacer()
                    if meetingStep == .recording {
                        Circle().fill(Look.recording).frame(width: 10, height: 10)
                    }
                }
                Divider()
                switch meetingStep {
                case .consent:
                    Label("Your microphone", systemImage: "mic")
                    Label("System audio", systemImage: "speaker.wave.2")
                case .practice: Text("Jamie and you · Zoom").foregroundStyle(Look.windowHint)
                case .recording:
                    Text("Jamie").font(Look.readingMedium).foregroundStyle(Look.windowHint)
                    Text("Let’s leave Friday at six. I’ll book the cabin and you can bring groceries.")
                case .notes:
                    Text("Leave Friday at 6 PM.").font(Look.setupBody)
                    Label("Jamie will book the cabin.", systemImage: "circle")
                    Label("You’ll bring groceries.", systemImage: "circle")
                case .preference: EmptyView()
                }
            }.font(Look.reading).padding(24).frame(maxWidth: 370)
                .background(Look.sheet, in: RoundedRectangle(cornerRadius: Look.SetupStyle.paperRadius))
        } else if meetings {
            let offer = path == .meetings && ask
            Button {
                tapped = true
            } label: {
                HStack(spacing: 16) {
                    Image(systemName: offer ? "bubble.left" : "waveform").font(Look.SetupStyle.previewIcon)
                        .symbolEffect(.bounce, value: tapped && !reduced)
                        .foregroundStyle(Look.setupViolet).frame(width: 46, height: 46)
                        .background(Look.setupViolet.opacity(0.12), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(
                            keepAutomatic && path == .meetings
                                ? "Automatic notes" : offer ? "Take notes on this call?" : "Take notes now"
                        ).font(Look.setupButton)
                        Text("Cabin weekend · Zoom").font(Look.reading).foregroundStyle(Look.windowHint)
                    }
                    Spacer(minLength: 0)
                }.padding(.horizontal, 20).frame(maxWidth: 342, minHeight: 80)
                    .background(Look.sheet, in: RoundedRectangle(cornerRadius: Look.SetupStyle.paperRadius))
                    .shadow(color: .black.opacity(0.10), radius: 14, y: 8)
            }.buttonStyle(.plain).accessibilityHint("Preview only. No recording starts.")
        } else if assistant {
            let bill = path == .welcome || selection == 0
            VStack(alignment: .leading, spacing: 16) {
                if answered {
                    Text(bill ? "$28 each." : "Walk the waterfront, stop for lunch, then explore the ferry building.")
                        .font(Look.setupBody)
                }
                HStack {
                    Text(bill ? "Split $84 three ways" : "Plan a Saturday in San Francisco")
                    Spacer()
                    Button {
                        answered.toggle()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill").font(.title)
                    }.buttonStyle(.plain).accessibilityLabel("Preview answer")
                }
            }.padding(20).frame(maxWidth: 370).background(
                Look.sheet, in: RoundedRectangle(cornerRadius: Look.SetupStyle.paperRadius))
        } else {
            Text("“It was $84 for the three of us.”").font(.custom("Georgia", size: 28))
                .padding(Look.SetupStyle.paperInset).frame(maxWidth: 400, minHeight: 180)
                .background(Look.sheet, in: RoundedRectangle(cornerRadius: Look.SetupStyle.paperRadius))
                .shadow(color: .black.opacity(0.09), radius: 14, y: 8)
        }
    }

    private var meetingDetail: String {
        switch meetingStep {
        case .preference: ""
        case .consent:
            "Morse records your microphone and what your Mac plays. Get everyone’s agreement first. macOS asks for access when you start recording."
        case .practice: "Your microphone stays off during practice."
        case .recording: "On a real call, the red dot means Morse is recording."
        case .notes: "Find your recordings and transcripts in Meetings."
        }
    }

    private var actionTitle: String {
        if meetingStep == .practice { return "Start practice" }
        if meetingStep == .recording { return "Stop" }
        if meetingStep == .notes { return revisiting ? "Done" : "Open Meetings" }
        if path == .assistant && !answered { return "Try question" }
        if path == .assistant { return model.canOpenChat ? "Open Chat" : "Set up Assistant" }
        return "Continue"
    }

    private func advance() {
        switch path {
        case .welcome:
            if meetings {
                model.setupStart = .meetings
            } else if assistant {
                model.setupStart = .assistant
            } else {
                dictate()
            }
        case .meetings:
            if let next = meetingStep.next { meetingStep = next; return }
            if !keepAutomatic {
                model.meetings.notes.startMode = ask ? .ask : .manual
            }
            if !revisiting { destination = .meetings }
            model.setupOpen = false
        case .assistant:
            if !answered { answered = true; return }
            if !revisiting { destination = .assistant }
            model.setupOpen = false
            if model.canOpenChat {
                model.openChat()
            } else {
                MainWindow.settings.show(.assistant, returningTo: revisiting ? nil : .assistant)
                destination = .settings
            }
        }
    }
}
