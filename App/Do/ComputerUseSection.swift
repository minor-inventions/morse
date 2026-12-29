import SwiftUI

/// Settings → Assistant: how Morse does what you ask with the "do it" key. Background mode
/// leaves you your pointer and keyboard; Drive mode, opt-in, takes them while it works.
struct ComputerUseSection: View {
    let model: AppModel
    @AppStorage(DoCoordinator.driveKey, store: AppDefaults.shared) private var drive = false

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x8) {
            SwitchRow("Drive mode: use my pointer and keyboard", isOn: $drive)
            Text(note).settingsNote()
            DecisionModelSection(model: model) { MainWindow.settings.push(.connection($0)) }
        }
    }

    private var note: String {
        let how =
            drive
            ? " Move the pointer to pause Morse. It checks the screen before continuing. Click, drag, scroll or type to take over."
            : " Morse works in the background, without moving your pointer."
        return model.assistantKeyHint + how
            + " Mac commands use no screenshots. A planning model can receive screen pictures for other tasks."
            + " Sending needs your approval. Deleting or paying waits on a 3-second countdown."
    }
}
