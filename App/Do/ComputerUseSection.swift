import SwiftUI

/// Settings → Assistant: how Morse does what you ask with the "do it" key. Background mode
/// leaves you your pointer and keyboard; Drive mode, opt-in, takes them while it works. The
/// decision model it asks about risky steps is picked here too.
struct ComputerUseSection: View {
    let model: AppModel
    @AppStorage(DoCoordinator.driveKey, store: AppDefaults.shared) private var drive = false

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x8) {
            SwitchRow("Drive mode: use my pointer and keyboard", isOn: $drive)
            Text(note).settingsNote()
            DecisionModelSection(settings: model.providers) { MainWindow.settings.push(.connection($0)) }
        }
    }

    private var note: String {
        let key =
            model.doing.keyLabel.isEmpty
            ? "Set a do-it key under Shortcuts." : "Hold \(model.doing.keyLabel), say what to do, let go."
        let how =
            drive
            ? " Morse moves your pointer and types as you would; touch the mouse or keyboard to take over."
            : " Morse works in the background, without moving your pointer."
        return key + how
            + " While it works, the planner you picked for the assistant gets a picture of your screen."
            + " Sending, deleting or paying waits on a 3-second countdown. Esc twice stops."
    }
}
