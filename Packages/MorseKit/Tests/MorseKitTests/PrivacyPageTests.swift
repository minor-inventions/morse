import CoreGraphics
import Foundation
import MorseContext
import Testing

@testable import MorseDictation
@testable import MorseShell

/// The panel beside System Settings that Morse's icon is dragged from.
@Suite("Privacy page helper")
struct PrivacyPageTests {
    @Test("Accessibility and Screen Recording take a drag; the microphone only a switch")
    func lines() {
        #expect(PrivacyPage.accessibility.takesDrag)
        #expect(PrivacyPage.screenRecording.takesDrag)
        #expect(!PrivacyPage.microphone.takesDrag)
        #expect(
            PrivacyPage.accessibility.line(forgotOld: true, app: "Morse")
                == "Drag Morse into the list above, then switch it on.")
        #expect(PrivacyPage.microphone.line(forgotOld: true, app: "Morse") == "Switch Morse on.")
        // Morse couldn't clear its old row itself: the user removes it first.
        #expect(
            PrivacyPage.accessibility.line(forgotOld: false, app: "Morse")
                == "Remove Morse with −, then drag it into the list above.")
        #expect(PrivacyPage.microphone.line(forgotOld: false, app: "Morse") == "Switch Morse on.")
        // A build made on this Mac is its own row in the list, named Morse Dev.
        #expect(
            PrivacyPage.accessibility.line(forgotOld: true, app: "Morse Dev")
                == "Drag Morse Dev into the list above, then switch it on.")
    }

    /// On macOS 26 a running app sees Accessibility and the microphone switched on at once
    /// (on Savi's Mac the same Morse process pasted after the switch); Screen Recording only
    /// after it reopens, and macOS asks to Quit & Reopen. The panel says so up front.
    @Test("Only Screen Recording reopens Morse, and says so first")
    func reopens() {
        #expect(PrivacyPage.screenRecording.reopens)
        #expect(!PrivacyPage.accessibility.reopens)
        #expect(!PrivacyPage.microphone.reopens)
        #expect(
            PrivacyPage.screenRecording.line(forgotOld: true, app: "Morse")
                == "Drag Morse into the list above and switch it on. Morse will reopen.")
        #expect(
            PrivacyPage.screenRecording.line(forgotOld: false, app: "Morse")
                == "Remove Morse with −, then drag it into the list above. Morse will reopen.")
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
    private let panel = CGSize(width: 400, height: 96)

    @Test("The list's column is the window less the sidebar")
    func column() {
        let column = SettingsWindow.listColumn(of: CGRect(x: 100, y: 200, width: 723, height: 625))
        #expect(column.minX == 100 + SettingsWindow.sidebar)
        #expect(column.maxX == 100 + 723 - SettingsWindow.rightMargin)
    }

    @Test("Sits under the window, centred on the list")
    func below() {
        let settings = CGRect(x: 400, y: 300, width: 723, height: 625)
        let frame = SettingsWindow.helperFrame(panel: panel, beside: settings, screen: screen)
        #expect(frame.maxY == 300 - SettingsWindow.gap)
        #expect(frame.midX == SettingsWindow.listColumn(of: settings).midX)
    }

    @Test("Inside the window's bottom, under the list, when the window reaches the screen's bottom")
    func inside() {
        let settings = CGRect(x: 400, y: 20, width: 723, height: 900)
        let frame = SettingsWindow.helperFrame(panel: panel, beside: settings, screen: screen)
        #expect(frame.minY == 20 + SettingsWindow.gap * 2)
        #expect(frame.midX == SettingsWindow.listColumn(of: settings).midX)
        #expect(settings.contains(frame))
    }

    @Test("Stays on screen when the window is half off it")
    func onScreen() {
        let settings = CGRect(x: -500, y: 400, width: 723, height: 600)
        let frame = SettingsWindow.helperFrame(panel: panel, beside: settings, screen: screen)
        #expect(screen.contains(frame))
    }
}
