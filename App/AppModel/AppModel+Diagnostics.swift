import AppKit
import MorseShell
import UniformTypeIdentifiers

extension AppModel {
    func exportDiagnostics() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.zip]
        panel.nameFieldStringValue = "Morse Diagnostics.zip"
        panel.message =
            "Save up to 100 recent traces for dictation, assistant, drawings, permissions and models. Includes timings and system details. No audio, messages, drawings or screenshots. Nothing is uploaded."
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            Task {
                do {
                    let data = try self.diagnostics.report()
                    try await Task.detached(priority: .utility) {
                        try DiagnosticBundle.write(report: data, to: url)
                    }.value
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } catch {
                    NSAlert(error: error).runModal()
                }
            }
        }
    }
}

#if DEBUG
    extension AppModel {
        func confirmCapture() {
            let alert = NSAlert()
            alert.messageText = "Capture generated visuals for 10 minutes?"
            alert.informativeText =
                "Up to 20 drawings and 3D attempts stay in memory until timeout, discard or quit. Labels and code may contain private information. Save a separate replay before time runs out to keep them."
            alert.addButton(withTitle: "Start Capture")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            diagnostics.capture.start()
        }

        func saveReplay() {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = "Morse Replay.json"
            panel.message =
                "Contains generated content and potentially executable scene code. This file will remain after capture expires."
            let session = diagnostics.capture.session
            panel.begin { [weak self] response in
                guard let self, response == .OK, let url = panel.url, session == diagnostics.capture.session else {
                    return
                }
                do {
                    try diagnostics.capture.save(to: url)
                    diagnostics.capture.clear()
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } catch { NSAlert(error: error).runModal() }
            }
        }
    }
#endif
