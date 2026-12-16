import CoreGraphics
import Foundation
import MorseContext
import MorseCore
import Testing

/// The panel beside System Settings that Morse's icon is dragged from.
@Suite("Privacy page helper")
struct PrivacyPageTests {
    @Test("Accessibility and Screen Recording take a drag; the microphone only a switch")
    func lines() {
        #expect(PrivacyPage.accessibility.takesDrag)
        #expect(PrivacyPage.screenRecording.takesDrag)
        #expect(!PrivacyPage.microphone.takesDrag)
        #expect(PrivacyPage.accessibility.line(forgotOld: true) == "Drag Morse into the list, then switch it on.")
        #expect(PrivacyPage.microphone.line(forgotOld: true) == "Switch Morse on.")
        // Morse couldn't clear its old row itself: the user removes it first.
        #expect(
            PrivacyPage.accessibility.line(forgotOld: false) == "Remove Morse with −, then drag it in again.")
        #expect(PrivacyPage.microphone.line(forgotOld: false) == "Switch Morse on.")
    }

    @Test("Each page opens its own list")
    func urls() {
        #expect(
            PrivacyPage.accessibility.url.absoluteString
                == "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        #expect(PrivacyPage.screenRecording.url.absoluteString.hasSuffix("?Privacy_ScreenCapture"))
        #expect(PrivacyPage.microphone.url.absoluteString.hasSuffix("?Privacy_Microphone"))
        #expect(PrivacyPage.accessibility.url == Problem.Fix.accessibility.url)
        #expect(PrivacyPage.accessibility.list == .accessibility)
        #expect(PrivacyPage.screenRecording.list == .screenRecording)
        #expect(PrivacyPage.microphone.list == nil)
    }

    private let settingsID = "com.apple.systempreferences"

    @Test("Finds System Settings' window among the others, ignoring menus and tiny ones")
    func findsSettings() {
        let windows = [
            OnScreenWindow(owner: "com.apple.finder", bounds: CGRect(x: 0, y: 0, width: 900, height: 700), layer: 0),
            OnScreenWindow(owner: settingsID, bounds: CGRect(x: 0, y: 0, width: 40, height: 20), layer: 0),
            OnScreenWindow(
                owner: settingsID, bounds: CGRect(x: 100, y: 80, width: 715, height: 600), layer: 0, number: 42),
            OnScreenWindow(owner: settingsID, bounds: CGRect(x: 0, y: 0, width: 1000, height: 30), layer: 25),
        ]
        #expect(SettingsWindow.find(in: windows)?.number == 42)
        #expect(SettingsWindow.find(in: Array(windows.prefix(1))) == nil)
    }

    @Test("Screen points from the window list's top-left origin to AppKit's bottom-left")
    func flips() {
        let flipped = SettingsWindow.appKit(CGRect(x: 100, y: 80, width: 715, height: 600), mainScreenHeight: 1080)
        #expect(flipped == CGRect(x: 100, y: 400, width: 715, height: 600))
    }

    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1055)
    private let panel = CGSize(width: 300, height: 92)

    @Test("Docks to the right of Settings, level with its top")
    func right() {
        let settings = CGRect(x: 400, y: 300, width: 715, height: 600)
        let frame = SettingsWindow.helperFrame(panel: panel, beside: settings, screen: screen)
        #expect(frame == CGRect(x: 1115 + SettingsWindow.gap, y: 900 - 92, width: 300, height: 92))
    }

    @Test("Goes left when the right edge is out of room")
    func left() {
        let settings = CGRect(x: 1300, y: 300, width: 600, height: 600)
        let frame = SettingsWindow.helperFrame(panel: panel, beside: settings, screen: screen)
        #expect(frame.maxX == 1300 - SettingsWindow.gap)
    }

    @Test("Sits inside Settings' bottom corner when neither side has room, and stays on screen")
    func inside() {
        let settings = CGRect(x: 0, y: -50, width: 1920, height: 1000)
        let frame = SettingsWindow.helperFrame(panel: panel, beside: settings, screen: screen)
        #expect(screen.contains(frame))
        #expect(frame.maxX == 1920 - SettingsWindow.gap)
        #expect(frame.minY == SettingsWindow.gap)
    }
}
