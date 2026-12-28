import SwiftUI

/// The example is local and fixed. A model is only connected in Assistant settings.
struct SetupMacPractice: View {
    let model: AppModel
    let back: () -> Void
    @State private var opening = false
    @State private var opened = false
    @State private var failed = false

    private var connected: Bool { !AppDefaults.snapshotting && model.assistant.isOn }

    var body: some View {
        VStack(spacing: 32) {
            if opened {
                SetupIntro(
                    title: "Calculator opened",
                    detail: connected
                        ? "Click the Morse pill to ask for another task."
                        : "Choose Mac commands in Assistant settings to keep going without an account.")
            } else {
                SetupIntro(
                    title: "Try your first task",
                    detail:
                        "Click the example to open Calculator on this Mac. No model or account needed.")
                Button {
                    Task { await practice() }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "plus.forwardslash.minus")
                        Text(opening ? "Opening Calculator…" : "Open Calculator").font(Look.setupButton)
                        Spacer()
                        Image(systemName: "arrow.up.circle.fill").font(.title)
                    }
                    .padding(.horizontal, 20).padding(.vertical, 12)
                    .foregroundStyle(Look.paper).background(Look.ink, in: Capsule())
                }.buttonStyle(.plain).disabled(opening)
                if failed {
                    Text("Couldn’t open Calculator. Try again or skip this example.").font(Look.reading)
                }
            }
            HStack(spacing: 16) {
                Button("Back", action: back).buttonStyle(.plain)
                Spacer()
                Button(opened ? "Done" : "Skip") { model.setupOpen = false }.buttonStyle(.plain)
                if !connected {
                    Button("Assistant settings") { model.openSettings(.assistant) }
                        .buttonStyle(SetupAction())
                }
            }.font(Look.readingMedium)
        }.frame(maxWidth: 460)
    }

    @MainActor private func practice() async {
        guard !opening, !AppDefaults.snapshotting, model.setupOpen else { return }
        opening = true
        failed = false
        defer { opening = false }
        do {
            let calculator = URL(fileURLWithPath: "/System/Applications/Calculator.app")
            _ = try await NSWorkspace.shared.openApplication(at: calculator, configuration: .init())
            opened = true
        } catch {
            failed = true
        }
    }
}
