import MorseCore
import MorseShell
import SwiftUI

struct SetupPermissions: View {
    let model: AppModel
    let practice: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var access: Setup { model.setupAccess }
    private var computer: Bool { access.mode == .computer }
    private var app: String { AppIdentity.current.name }

    var body: some View {
        VStack(spacing: 32) {
            Button {
                model.privacyHelper.close()
                model.setupAccess.select(access.mode)
                model.setupStart = .welcome
            } label: {
                Label("Back", systemImage: "chevron.left")
            }.buttonStyle(.plain).keyboardShortcut("[", modifiers: .command).frame(
                maxWidth: .infinity, alignment: .leading)
            SetupIntro(
                title: computer ? "Use Morse with your Mac" : "Dictate with Morse",
                detail: computer
                    ? "Try opening an app without granting access. Allow these only for tasks that need them."
                    : "Speak a few words and Morse will type them where you’re working.")
            VStack(spacing: 0) {
                ForEach(access.required, id: \.self) { page in
                    if page != access.required.first { Hairline().padding(.horizontal, 20) }
                    permission(page)
                }
            }
            .background(Look.sheet, in: RoundedRectangle(cornerRadius: Look.Radius.lg))
            .overlay(RoundedRectangle(cornerRadius: Look.Radius.lg).strokeBorder(Look.rule))
            .animation(reduced ? nil : .easeOut(duration: 0.18), value: access)
            HStack(spacing: 16) {
                Button(computer ? "Just set up dictation" : "Set up Mac control") {
                    model.privacyHelper.close()
                    model.setupAccess.select(computer ? .dictation : .computer)
                    model.refreshSetup()
                }.buttonStyle(.plain).foregroundStyle(Look.setupLink)
                Spacer()
                if access.missing == nil {
                    Button("Try Morse", action: practice).buttonStyle(SetupCapsule())
                } else {
                    if computer { Button("Try Morse", action: practice).buttonStyle(SetupCapsule()) }
                    Button(MainWindow.settings.presentingSetup ? "Back to Settings" : "Set up later") {
                        model.setupOpen = false
                    }
                    .buttonStyle(.plain).foregroundStyle(Look.windowHint)
                    .help("Return in Settings → Set up Morse")
                }
            }.font(Look.readingMedium)
        }.frame(maxWidth: 540)
    }

    private func permission(_ page: PrivacyPage) -> some View {
        let (icon, title, detail) = copy(page)
        let tint = page == .screenRecording ? Look.setupViolet : Look.setupLink
        let restart = page == .screenRecording && access.restartNeeded
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                Image(systemName: icon).font(.title2.weight(.medium))
                    .foregroundStyle(tint)
                    .frame(width: 44, height: 44)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: Look.Radius.md))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(Look.setupButton)
                    Text(detail).font(Look.reading).foregroundStyle(Look.windowHint)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if access.allowed(page) {
                    Label("Allowed", systemImage: "checkmark").font(Look.bodyStrong).foregroundStyle(Look.success)
                } else {
                    let label =
                        restart
                        ? "Reopen"
                        : access.waiting(for: page) || access.recovered == page
                            || (page == .microphone && access.mic == .denied) ? "Settings" : "Allow"
                    let action = Button {
                        if restart { model.reopenWhenIdle() } else { model.allowInSetup(page) }
                    } label: {
                        Text(label).frame(minWidth: 56)
                    }.accessibilityLabel("\(label) for \(title)")
                    action.buttonStyle(SetupAction(primary: access.missing == page))
                }
            }
            if !access.allowed(page) && page.takesDrag && !restart {
                if access.recovered == page {
                    Text("Still on? Remove \(app) with −, then add this copy again and turn it on.")
                        .font(Look.body).foregroundStyle(Look.windowHint)
                }
                if access.offersReopen(for: page) {
                    HStack {
                        Text(access.recovered == page ? "Added it again?" : "Already switched on?")
                            .foregroundStyle(Look.windowHint)
                        Button("Reopen \(app)") { model.reopenWhenIdle() }
                            .buttonStyle(.plain).foregroundStyle(Look.setupLink)
                    }.font(Look.bodyMedium)
                }
            }
        }.padding(20)
    }

    private func copy(_ page: PrivacyPage) -> (String, String, String) {
        switch page {
        case .accessibility:
            (
                "accessibility", "Accessibility",
                computer ? "Click and type when you ask." : "Paste your words at the cursor."
            )
        case .screenRecording:
            (
                "macwindow", "Screen Recording",
                access.restartNeeded ? "Reopen to finish setup." : "See your screen during a task."
            )
        case .microphone:
            (
                "mic", "Microphone",
                access.mic == .denied ? "Turn on \(app) in System Settings." : "Listen when you start dictating."
            )
        }
    }
}

struct SetupIntro: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
                .resizable().frame(width: 72, height: 72).accessibilityHidden(true)
            Text(title).font(.largeTitle.bold()).tracking(-0.6).accessibilityAddTraits(.isHeader)
            Text(detail).font(Look.reading).foregroundStyle(Look.windowHint)
                .fixedSize(horizontal: false, vertical: true)
        }.multilineTextAlignment(.center)
    }
}

struct SetupAction: ButtonStyle {
    var primary = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Look.bodyStrong)
            .foregroundStyle(primary ? Look.setupActionText : Look.ink)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(primary ? Look.setupAction : Look.selected, in: Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Capsule())
    }
}
