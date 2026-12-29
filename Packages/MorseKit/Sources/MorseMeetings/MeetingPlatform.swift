import Foundation

/// A meeting app Morse knows: how to tell a call in it, and how to read who is there.
/// To support another one, add a value here and list it in `all`.
public struct MeetingPlatform: Sendable, Identifiable {
    public let id: String
    public let name: String
    /// Bundle IDs of its own app. Its helpers (`<id>.helper`) count too.
    let apps: [String]
    /// Whether a web page is one of its calls.
    let isCall: @Sendable (URL) -> Bool
    /// The colour it draws around whoever is talking.
    let ring: SpeakingRing
    /// Who a window or page shows. Nil when it isn't showing a call.
    let read: @Sendable (InterfaceTree) -> CallView?

    public static let all: [MeetingPlatform] = [.zoom, .meet, .teams]

    public static func named(_ id: String) -> MeetingPlatform? { all.first { $0.id == id } }

    static func app(_ bundleID: String) -> MeetingPlatform? {
        all.first { $0.isApp(bundleID) }
    }

    /// Its own app, whose windows are all its own. A browser's need their address checked first.
    func isApp(_ bundleID: String) -> Bool { apps.contains { Bundles.belongs(bundleID, to: $0) } }

    static func page(_ url: URL) -> MeetingPlatform? {
        guard url.scheme == "https" else { return nil }
        return all.first { $0.isCall(url) }
    }
}

enum Bundles {
    static let browsers = [
        "com.google.Chrome", "company.thebrowser.Browser", "company.thebrowser.dia", "com.brave.Browser",
        "com.microsoft.edgemac", "com.vivaldi.Vivaldi", "com.operasoftware.Opera", "org.chromium.Chromium",
        "org.mozilla.firefox", "com.apple.Safari",
    ]
    /// Safari's pages use the mic from a process that isn't named after it.
    private static let helpers = [
        "com.apple.WebKit": "com.apple.Safari", "org.mozilla.plugincontainer": "org.mozilla.firefox",
    ]

    static func belongs(_ bundleID: String, to app: String) -> Bool {
        let (id, app) = (bundleID.lowercased(), app.lowercased())
        return id == app || id.hasPrefix(app + ".")
    }

    static func browser(_ bundleID: String) -> String? {
        if let helper = helpers.first(where: { belongs(bundleID, to: $0.key) }) { return helper.value }
        return browsers.first { belongs(bundleID, to: $0) }
    }
}

/// Someone in a call, by the name the meeting app shows.
public struct Person: Hashable, Sendable, Codable {
    public let name: String
    public let isMe: Bool

    public init(name: String, isMe: Bool = false) {
        (self.name, self.isMe) = (name, isMe)
    }
}

/// What one look at a call says.
struct CallView: Equatable, Sendable {
    var people: [Person] = []
    /// Names the app itself marks as talking.
    var speaking: [String] = []
    /// Where each name is drawn, for finding the ring around it.
    var labels: [Label] = []
    /// Whether the user is muted, by the app's own microphone button. Nil when it can't be told.
    var muted: Bool?

    struct Label: Equatable, Sendable {
        let name: String
        let frame: CGRect
    }
}

extension MeetingPlatform {
    static let zoom = MeetingPlatform(
        id: "zoom", name: "Zoom", apps: ["us.zoom.xos"],
        isCall: { url in
            guard let host = url.host()?.lowercased(), host == "zoom.us" || host.hasSuffix(".zoom.us") else {
                return false
            }
            return url.path().hasPrefix("/wc/") || url.path().hasPrefix("/j/")
        },
        ring: SpeakingRing(hue: 65...155, saturation: 0.45, brightness: 0.35),
        read: { tree in
            let tiles = tree.nodes.compactMap { node -> (person: String, active: Bool, frame: CGRect?)? in
                guard let text = node.labels.first(where: { $0.localizedCaseInsensitiveContains("computer audio") }),
                    let comma = text.firstIndex(of: ",")
                else { return nil }
                let name = String(text[..<comma])
                return (name, text.localizedCaseInsensitiveContains("active speaker"), node.frame)
            }
            let buttons = Set(tree.nodes.filter { $0.role == "AXButton" }.map(\.identifier))
            guard !tiles.isEmpty || buttons.isSuperset(of: ["leave", "audio"]) else { return nil }
            var view = CallView()
            for list in tree.nodes where list.role == "AXOutline" && list.labels.contains("Participants list") {
                for row in tree.inside(list) where row.role == "AXRow" {
                    let names = tree.inside(row).filter { $0.role == "AXStaticText" }
                    guard names.count == 1, let label = names[0].labels.first else { continue }
                    view.add(label)
                }
            }
            for tile in tiles {
                view.add(tile.person)
                let name = PersonName(tile.person).name
                if tile.active { view.speaking.append(name) }
                if let frame = tile.frame { view.labels.append(.init(name: name, frame: frame)) }
            }
            view.readMute(in: tree.nodes.filter { $0.identifier == "audio" }, muted: "unmute", open: "mute")
            // The toolbar hides, and the user's own tile still says it.
            if view.muted == nil, let me = view.people.first(where: \.isMe),
                let mine = tree.nodes.flatMap(\.labels).first(where: {
                    PersonName(String($0.prefix { $0 != "," })).name == me.name
                        && $0.localizedCaseInsensitiveContains("computer audio")
                })
            {
                view.muted = mine.localizedCaseInsensitiveContains("computer audio muted")
            }
            return view
        })

    static let meet = MeetingPlatform(
        id: "meet", name: "Google Meet", apps: [],
        isCall: isMeetCall,
        ring: SpeakingRing(hue: 195...238, saturation: 0.45, brightness: 0.45),
        read: { tree in
            guard let page = tree.page(where: isMeetCall) else { return nil }
            let inside = tree.inside(page)
            guard inside.contains(where: { $0.role == "AXButton" && $0.labels.contains("Leave call") }) else {
                return nil
            }
            var view = CallView()
            for list in inside where list.role == "AXList" && list.labels.contains("Participants") {
                for row in tree.children(of: list) where row.role == "AXGroup" {
                    guard let name = row.labels.first else { continue }
                    let me = tree.inside(row).contains {
                        $0.role == "AXStaticText"
                            && ($0.labels.contains("(You)") || $0.labels.contains(name + " (You)"))
                    }
                    view.add(name, isMe: me)
                }
            }
            // With the People panel closed, each tile's own buttons still name who it shows.
            for button in inside where button.role == "AXButton" || button.role == "AXPopUpButton" {
                for label in button.labels {
                    guard let match = label.wholeMatch(of: /(?:More options for|Pin) (.+?)(?: to your main screen)?/)
                    else { continue }
                    view.add(String(match.1))
                }
            }
            view.findLabels(in: inside)
            view.readMute(in: inside, muted: "turn on microphone", open: "turn off microphone")
            return view
        })

    static let teams = MeetingPlatform(
        id: "teams", name: "Microsoft Teams", apps: ["com.microsoft.teams2", "com.microsoft.teams"],
        isCall: isTeamsPage,
        ring: SpeakingRing(hue: 235...295, saturation: 0.35, brightness: 0.35),
        read: { tree in
            guard let page = tree.page(where: isTeamsPage) else { return nil }
            let inside = tree.inside(page)
            guard inside.contains(where: { $0.role == "AXToolbar" && $0.labels.contains("Meeting controls") }),
                inside.contains(where: { $0.role == "AXButton" && $0.labels.contains("Leave") })
            else { return nil }
            var view = CallView()
            for list in inside where list.role == "AXOutline" && list.labels.contains("Attendees") {
                for row in tree.inside(list) where row.role == "AXRow" {
                    // "Alex, Organizer, Muted": the text that starts the row is the name.
                    let name = tree.inside(row).lazy.filter { $0.role == "AXStaticText" }.flatMap(\.labels)
                        .first { name in row.labels.contains { $0.hasPrefix(name + ", ") } }
                    if let name { view.add(name) }
                }
            }
            view.findLabels(in: inside)
            view.readMute(in: inside, muted: "unmute mic", open: "mute mic")
            return view
        })
}

@Sendable private func isMeetCall(_ url: URL) -> Bool {
    url.host() == "meet.google.com" && url.path().wholeMatch(of: /\/(meet\/)?[a-z]{3}-[a-z]{4}-[a-z]{3}\/?/) != nil
}

/// Teams keeps one address in and out of calls, so its page only counts while it uses the mic.
@Sendable private func isTeamsPage(_ url: URL) -> Bool {
    ["teams.live.com", "teams.microsoft.com", "teams.cloud.microsoft"].contains(url.host() ?? "")
}

/// A shown name without what the app adds to it: "Alex (Host, me)" is Alex, and this Mac's user.
struct PersonName: Equatable {
    let name: String
    let isMe: Bool

    init(_ shown: String) {
        var name = shown.trimmingCharacters(in: .whitespacesAndNewlines)
        var isMe = false
        while let match = name.firstMatch(of: /\s*\(([^()]*)\)$/) {
            let notes = match.1.lowercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard !notes.isEmpty, notes.allSatisfy({ ["me", "you", "host", "co-host", "guest"].contains($0) }) else {
                break
            }
            if notes.contains("me") || notes.contains("you") { isMe = true }
            name.removeSubrange(match.range)
        }
        (self.name, self.isMe) = (name, isMe)
    }
}

extension CallView {
    mutating func add(_ shown: String, isMe: Bool = false) {
        let read = PersonName(shown)
        guard !read.name.isEmpty, read.name.count <= 80 else { return }
        let me = isMe || read.isMe
        if let index = people.firstIndex(where: { $0.name == read.name }) {
            if me { people[index] = Person(name: read.name, isMe: true) }
        } else {
            people.append(Person(name: read.name, isMe: me))
        }
    }

    /// The button says what pressing it would do, sometimes with a shortcut after it.
    mutating func readMute(in nodes: [InterfaceNode], muted: String, open: String) {
        for label in nodes.lazy.filter({ $0.role == "AXButton" }).flatMap(\.labels).map({ $0.lowercased() }) {
            if label.hasPrefix(muted) { return self.muted = true }
            if label.hasPrefix(open) { return self.muted = false }
        }
    }

    /// Every place a known name is written, tiles included. A ring only ever surrounds a tile.
    mutating func findLabels(in nodes: [InterfaceNode]) {
        let names = Set(people.map(\.name))
        for node in nodes where node.role == "AXStaticText" {
            guard let frame = node.frame,
                let name = node.labels.map({ PersonName($0).name }).first(where: names.contains)
            else { continue }
            labels.append(Label(name: name, frame: frame))
        }
    }
}
