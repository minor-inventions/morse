import CoreGraphics
import Foundation
import MorseContext
import Testing

@testable import MorseDictation
@testable import MorseShell

/// The panel beside System Settings that Morse's icon is dragged from.
@Suite("Privacy page helper")
struct PrivacyPageTests {
    @Test func hidingSettingsKeepsTheWatchUntilQuit() {
        let start = Date(timeIntervalSince1970: 0)
        var watch = PrivacyWatch(now: start)
        #expect(watch.update(visible: false, running: false, now: start) == .hide)
        #expect(watch.update(visible: true, running: true, now: start) == .show)
        #expect(watch.update(visible: false, running: true, now: start.addingTimeInterval(60)) == .hide)
        #expect(watch.update(visible: true, running: true, now: start.addingTimeInterval(61)) == .show)
        #expect(watch.update(visible: false, running: false, now: start.addingTimeInterval(62)) == .stop)
    }

    @Test func launchTimeoutOnlyAppliesWhenSettingsNeverStarts() {
        let start = Date(timeIntervalSince1970: 0)
        var watch = PrivacyWatch(now: start)
        let later = start.addingTimeInterval(11)
        #expect(watch.update(visible: false, running: false, now: later) == .stop)
        var hidden = PrivacyWatch(now: start)
        #expect(hidden.update(visible: false, running: true, now: later) == .hide)
        #expect(hidden.update(visible: false, running: false, now: later) == .stop)
    }

    @Test("Accessibility and Screen Recording take a drag; the microphone only a switch")
    func lines() {
        #expect(PrivacyPage.accessibility.takesDrag)
        #expect(PrivacyPage.screenRecording.takesDrag)
        #expect(!PrivacyPage.microphone.takesDrag)
        for retry in [true, false] {
            #expect(PrivacyPage.microphone.line(retry: retry, app: "Morse") == "Switch Morse on.")
            #expect(PrivacyPage.accessibility.line(retry: retry, app: "Morse Dev").contains("Morse Dev"))
        }
        #expect(PrivacyPage.accessibility.line(retry: false).contains("drag"))
    }

    @Test("Only Screen Recording prompts for Quit & Reopen on the first visit")
    func reopens() {
        for page in PrivacyPage.allCases {
            #expect(page.line(retry: false).contains("Quit & Reopen") == (page == .screenRecording))
        }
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
