import SwiftUI

/// Settings → Assistant: how Morse does what you ask with the "do it" key. Background mode
/// leaves you your pointer and keyboard; Drive mode, opt-in, takes them while it works. The
/// decision model it asks about risky steps, and whether its replies are read aloud, are
/// picked here too.
struct ComputerUseSection: View {
    let model: AppModel
    @AppStorage(DoCoordinator.driveKey, store: AppDefaults.shared) private var drive = false
    @AppStorage(DoCoordinator.speakKey, store: AppDefaults.shared) private var speak = true

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x8) {
            SwitchRow("Drive mode: use my pointer and keyboard", isOn: $drive)
            Text(note).settingsNote()
            SwitchRow("Speak replies", isOn: $speak)
            Text("What Morse says while it works is always written in the pill; this reads it aloud too, on this Mac.")
                .settingsNote()
            DecisionModelSection(model: model) { MainWindow.settings.push(.connection($0)) }
        }
    }

    private var note: String {
        let key: String
        if !model.assistant.isOn {
            key = "Turn on Assistant to use its shortcut."
        } else if model.doing.keyLabel.isEmpty {
            key = "Choose a shortcut on the Assistant page."
        } else {
            key = "Hold \(model.doing.keyLabel), say what to do, let go."
        }
        let how =
            drive
            ? " Morse moves your pointer and types as you would; touch the mouse or keyboard to take over."
            : " Morse works in the background, without moving your pointer."
        return key + how
            + " While it works, the planner you picked for the assistant gets a picture of your screen."
            + " Sending, deleting or paying waits on a 3-second countdown. Esc twice stops."
    }
}
