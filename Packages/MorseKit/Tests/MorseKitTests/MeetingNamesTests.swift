import Foundation
import Testing

@testable import MorseMeetings

/// Reading who is in a call, and who is talking, from what each app shows.
struct MeetingNamesTests {
    /// A window from indented lines: "role|text|identifier or address|x,y,w,h".
    static func tree(_ outline: String) -> InterfaceTree {
        var tree = InterfaceTree()
        var open: [Int] = []
        for line in outline.split(separator: "\n") {
            let depth = line.prefix { $0 == " " }.count / 2
            let parts = line.trimmingCharacters(in: .whitespaces).components(separatedBy: "|")
            var node = InterfaceNode(parent: depth == 0 ? nil : open[depth - 1], role: "AX" + parts[0])
            if parts.count > 1 { node.detail = parts[1] }
            if parts.count > 2 {
                node.identifier = parts[2]
                node.url = URL(string: parts[2])
            }
            if parts.count > 3 {
                let numbers = parts[3].split(separator: ",").compactMap { Double($0) }
                node.frame = CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
            }
            open = Array(open.prefix(depth)) + [tree.add(node)]
        }
        return tree
    }

    @Test func zoomTilesNameEveryoneAndTheSpeaker() {
        let view = MeetingPlatform.zoom.read(
            Self.tree(
                """
                Window|Zoom Meeting
                  Button|Leave|leave
                  Button|Mute|audio
                  Group|Priya Shah, Computer audio unmuted, Video on, active speaker
                  Group|Sam Lee, Computer audio muted, Video off
                  Outline|Participants list
                    Row|
                      StaticText|Alex Kim (Host, me)
                    Row|
                      StaticText|Sam Lee
                """))
        #expect(
            view?.people == [
                Person(name: "Alex Kim", isMe: true), Person(name: "Sam Lee"), Person(name: "Priya Shah"),
            ])
        #expect(view?.speaking == ["Priya Shah"])
    }

    @Test func meetListsPeopleOnlyInsideACall() {
        let page = """
            Window|Meet
              WebArea||https://meet.google.com/abc-defg-hij
                LEAVE
                List|Participants
                  Group|Alex
                    StaticText|Alex
                    StaticText|(You)
                  Group|Priya
                    StaticText|Priya||10,10,60,16
            """
        let view = MeetingPlatform.meet.read(
            Self.tree(page.replacingOccurrences(of: "LEAVE", with: "Button|Leave call")))
        #expect(view?.people == [Person(name: "Alex", isMe: true), Person(name: "Priya")])
        #expect(view?.labels.map(\.name) == ["Priya"])
        #expect(view?.speaking == [])
        // The lobby has the same address.
        #expect(
            MeetingPlatform.meet.read(Self.tree(page.replacingOccurrences(of: "LEAVE", with: "Button|Join now"))) == nil
        )
    }

    @Test func meetTilesNamePeopleWithThePanelClosed() {
        let view = MeetingPlatform.meet.read(
            Self.tree(
                """
                WebArea||https://meet.google.com/abc-defg-hij
                  Button|Leave call
                  Button|Pin Priya Shah to your main screen
                  Button|More options for Priya Shah
                  Button|More options
                  StaticText|Priya Shah||10,10,60,16
                """))
        #expect(view?.people == [Person(name: "Priya Shah")])
        #expect(view?.labels.count == 1)
    }

    @Test func teamsNamesComeFromTheAttendeesList() {
        let view = MeetingPlatform.teams.read(
            Self.tree(
                """
                WebArea||https://teams.live.com/v2/
                  Toolbar|Meeting controls
                  Button|Leave
                  Outline|Attendees
                    Row|In this meeting, 2 total
                      StaticText|In this meeting (2)
                    Row|Alex, Organizer, Muted
                      StaticText|Alex
                      StaticText|Organizer
                    Row|Priya, Unmuted
                      StaticText|Priya
                """))
        #expect(view?.people.map(\.name) == ["Alex", "Priya"])
    }

    @Test(arguments: [
        ("zoom", "Window|Zoom\n  Button|Leave|leave\n  Button|LABEL|audio", "Unmute my audio", "Mute my audio"),
        (
            "meet", "WebArea||https://meet.google.com/abc-defg-hij\n  Button|Leave call\n  Button|LABEL",
            "Turn on microphone (⌘ + d)", "Turn off microphone"
        ),
        (
            "teams",
            "WebArea||https://teams.live.com/v2/\n  Toolbar|Meeting controls\n    Button|LABEL\n  Button|Leave",
            "Unmute mic", "Mute mic"
        ),
    ]) func theMuteButtonSaysWhetherTheCallHearsYou(app: String, window: String, muted: String, open: String) {
        func read(_ label: String) -> Bool? {
            MeetingPlatform.named(app)?.read(Self.tree(window.replacingOccurrences(of: "LABEL", with: label)))?.muted
        }
        #expect(read(muted) == true)
        #expect(read(open) == false)
        #expect(read("Something else") == nil)
    }

    @Test func zoomsOwnTileSaysMutedWhenTheToolbarHides() {
        func read(_ state: String) -> Bool? {
            MeetingPlatform.zoom.read(
                Self.tree(
                    """
                    Window|Zoom Meeting
                      Group|Sam Lee, Computer audio unmuted
                      Group|Alex Kim, Computer audio \(state)
                      Outline|Participants list
                        Row|
                          StaticText|Alex Kim (Host, me)
                    """))?.muted
        }
        #expect(read("muted") == true)
        #expect(read("unmuted") == false)
    }

    @Test func namesKeepTheirOwnBrackets() {
        #expect(PersonName("Alex (Sam) (Guest)").name == "Alex (Sam)")
        #expect(PersonName("Alex (Acme)").name == "Alex (Acme)")
        #expect(PersonName("Alex (Host, me)").isMe)
        #expect(!PersonName("Alex (Host)").isMe)
    }

    /// Two tiles side by side, 200 points wide, each with a name near its bottom left. One has a
    /// ring of `colour`.
    static func picture(_ colour: (UInt8, UInt8, UInt8), scale: Int = 1) -> SpeakingRing.Picture {
        let (width, height) = (420 * scale, 200 * scale)
        var pixels = [UInt8](repeating: 30, count: width * height * 4)
        for y in 0..<height {
            for x in 210 * scale..<410 * scale {
                let edge = 3 * scale
                guard y < edge || y >= height - edge || x < 210 * scale + edge || x >= 410 * scale - edge else {
                    continue
                }
                let at = (y * width + x) * 4
                (pixels[at], pixels[at + 1], pixels[at + 2]) = colour
            }
        }
        return .init(
            pixels: pixels, width: width, height: height, scale: Double(scale),
            window: CGRect(x: 100, y: 50, width: 420, height: 200))
    }

    static let labels = [
        CallView.Label(name: "Alex", frame: CGRect(x: 110, y: 225, width: 60, height: 14)),
        CallView.Label(name: "Priya", frame: CGRect(x: 320, y: 225, width: 60, height: 14)),
    ]

    @Test(arguments: [1, 2]) func theRingSaysWhoIsTalking(scale: Int) {
        let blue = Self.picture((26, 115, 232), scale: scale)
        #expect(MeetingPlatform.meet.ring.lit(Self.labels, in: blue) == ["Priya"])
        #expect(MeetingPlatform.zoom.ring.lit(Self.labels, in: blue) == [])
        #expect(MeetingPlatform.zoom.ring.lit(Self.labels, in: Self.picture((35, 217, 89), scale: scale)) == ["Priya"])
        #expect(
            MeetingPlatform.teams.ring.lit(Self.labels, in: Self.picture((127, 133, 245), scale: scale)) == ["Priya"])
        #expect(MeetingPlatform.meet.ring.lit(Self.labels, in: Self.picture((200, 200, 200), scale: scale)) == [])
    }

    @Test func aNameOutsideTheWindowIsLeftOut() {
        let label = CallView.Label(name: "Sam", frame: CGRect(x: 0, y: 0, width: 60, height: 14))
        #expect(MeetingPlatform.meet.ring.lit([label], in: Self.picture((26, 115, 232))) == [])
    }
}
