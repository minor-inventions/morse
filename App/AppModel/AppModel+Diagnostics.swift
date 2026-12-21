import AppKit
import MorseShell
import UniformTypeIdentifiers

extension AppModel {
    func exportDiagnostics() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.zip]
        panel.nameFieldStringValue = "Morse Diagnostics.zip"
        panel.message =
            "Save up to 100 recent routing and drawing traces with timings, model and system details. No prompts, drawings or screenshots. Nothing is uploaded."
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
