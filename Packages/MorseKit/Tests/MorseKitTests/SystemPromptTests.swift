import CoreGraphics
import Testing

@testable import MorseContext

@Suite struct SystemPromptTests {
    private func window(_ pid: Int32, _ width: Double = 260, _ height: Double = 384, alpha: Double = 1) -> [String: Any]
    {
        [
            kCGWindowOwnerPID as String: pid, kCGWindowAlpha as String: alpha,
            kCGWindowBounds as String: ["X": 100.0, "Y": 100.0, "Width": width, "Height": height],
        ]
    }

    private func showing(_ windows: [[String: Any]]) -> Bool {
        SystemPrompt.isShowing(in: windows) { [1: "com.apple.SecurityAgent", 2: "com.google.Chrome"][$0] }
    }

    @Test("Only a system process's window that can be seen counts as a prompt")
    func showing() {
        #expect(showing([window(2), window(1)]))
        #expect(!showing([window(2), window(3)]))
        #expect(!showing([window(1, alpha: 0), window(1, 1, 1)]))
        #expect(!showing([]))
    }
}
