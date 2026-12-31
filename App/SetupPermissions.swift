import MorseCore
import MorseShell
import MorseText
import SwiftUI

struct SetupPermissions: View {
    let model: AppModel
    let practice: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var access: Setup { model.setupAccess }
    private var app: String { AppIdentity.current.name }

    var body: some View {
        VStack(spacing: 32) {
            Button {
                model.privacyHelper.close()
                model.setupAccess.cancelRequest()
                model.setupStart = .welcome
            } label: {
                Label("Back", systemImage: "chevron.left")
            }.buttonStyle(.plain).keyboardShortcut("[", modifiers: .command).frame(
                maxWidth: .infinity, alignment: .leading)
            SetupIntro(
                title: "Dictate with Morse",
                detail: "Speak a few words and Morse will type them where you’re working.")
            VStack(spacing: 0) {
                ForEach(Setup.required, id: \.self) { page in
                    if page != Setup.required.first { Hairline().padding(.horizontal, 20) }
                    permission(page)
                }
            }
            .background(Look.sheet, in: RoundedRectangle(cornerRadius: Look.Radius.lg))
            .overlay(RoundedRectangle(cornerRadius: Look.Radius.lg).strokeBorder(Look.rule))
            .animation(reduced ? nil : .easeOut(duration: 0.18), value: access)
            HStack(spacing: 16) {
                Spacer()
                if access.missing == nil {
                    Button("Try Morse", action: practice).buttonStyle(SetupCapsule())
                } else {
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
        let tint = Look.setupLink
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
                        access.waiting(for: page) || access.recovered == page
                            || (page == .microphone && access.mic == .denied) ? "Settings" : "Allow"
                    let action = Button {
                        model.allowInSetup(page)
                    } label: {
                        Text(label).frame(minWidth: 56)
                    }.accessibilityLabel("\(label) for \(title)")
                    action.buttonStyle(SetupAction(primary: access.missing == page))
                }
            }
            if !access.allowed(page) && page.takesDrag {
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
                "accessibility", "Accessibility", "Paste your words at the cursor."
            )
        case .microphone:
            (
                "mic", SettingsPresentation.label(.mic),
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
