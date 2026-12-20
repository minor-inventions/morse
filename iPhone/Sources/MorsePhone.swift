import AppIntents
import SwiftUI

@main
struct MorsePhone: App {
    @State private var session: Session

    init() {
        let session = Session()
        _session = State(initialValue: session)
        AppDependencyManager.shared.add(dependency: session)
    }

    var body: some Scene {
        WindowGroup {
            if #available(iOS 27.1, *) {
                CommandView(session: session)
                    .onHingeChange { _, context in
                        if context.hinge != nil { session.useFoldingIsland() }
                    }
            } else {
                CommandView(session: session)
            }
        }
    }
}

struct TalkToMorse: AppIntent {
    static let title: LocalizedStringResource = "Talk to Morse"
    static let description = IntentDescription("Open Morse and listen for one command on this iPhone.")
    static var supportedModes: IntentModes { .foreground(.immediate) }
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }
    @Dependency private var session: Session

    @MainActor func perform() async throws -> some IntentResult {
        try await session.listen()
        return .result()
    }
}

struct MorseShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: TalkToMorse(),
            phrases: ["Talk to \(.applicationName)", "Start \(.applicationName)"],
            shortTitle: "Talk to Morse", systemImageName: "waveform"
        )
    }
}
