import Foundation

/// Apps Morse can open straight away. It finds any other app on the phone by the name under its icon.
struct PhoneApp: Equatable, Sendable {
    let name: String
    let bundleID: String
    /// Opens the app without private interfaces. Carries no request text.
    var launchURL: URL?

    init(_ name: String, _ bundleID: String, _ url: String? = nil) {
        self.name = name
        self.bundleID = bundleID
        launchURL = url.flatMap(URL.init(string:))
    }

    static let calculator = PhoneApp("Calculator", "com.apple.calculator")

    static let all: [PhoneApp] = [
        calculator,
        PhoneApp("Notes", "com.apple.mobilenotes", "mobilenotes://"),
        PhoneApp("Calendar", "com.apple.mobilecal", "calshow://"),
        PhoneApp("Maps", "com.apple.Maps", "maps://"),
        PhoneApp("Settings", "com.apple.Preferences"),
        PhoneApp("Reminders", "com.apple.reminders"),
        PhoneApp("Messages", "com.apple.MobileSMS"),
        PhoneApp("Mail", "com.apple.mobilemail"),
        PhoneApp("Safari", "com.apple.mobilesafari"),
        PhoneApp("Photos", "com.apple.mobileslideshow"),
        PhoneApp("Camera", "com.apple.camera"),
        PhoneApp("Clock", "com.apple.mobiletimer"),
        PhoneApp("Weather", "com.apple.weather"),
        PhoneApp("Music", "com.apple.Music"),
        PhoneApp("Podcasts", "com.apple.podcasts"),
        PhoneApp("News", "com.apple.news"),
        PhoneApp("Stocks", "com.apple.stocks"),
        PhoneApp("Contacts", "com.apple.MobileAddressBook"),
        PhoneApp("Files", "com.apple.DocumentsApp"),
        PhoneApp("Shortcuts", "com.apple.shortcuts"),
        PhoneApp("Voice Memos", "com.apple.VoiceMemos"),
        PhoneApp("Find My", "com.apple.findmy"),
        PhoneApp("Home", "com.apple.Home"),
        PhoneApp("Translate", "com.apple.Translate"),
        PhoneApp("App Store", "com.apple.AppStore"),
        PhoneApp("Spotify", "com.spotify.client"),
        PhoneApp("YouTube", "com.google.ios.youtube"),
        PhoneApp("Gmail", "com.google.Gmail"),
        PhoneApp("Google Maps", "com.google.Maps"),
        PhoneApp("Chrome", "com.google.chrome.ios"),
        PhoneApp("Slack", "com.tinyspeck.chatlyio"),
        PhoneApp("Discord", "com.hammerandchisel.discord"),
        PhoneApp("WhatsApp", "net.whatsapp.WhatsApp"),
        PhoneApp("Telegram", "ph.telegra.Telegraph"),
        PhoneApp("Instagram", "com.burbn.instagram"),
        PhoneApp("X", "com.atebits.Tweetie2"),
        PhoneApp("Reddit", "com.reddit.Reddit"),
        PhoneApp("Notion", "notion.id"),
        PhoneApp("Uber", "com.ubercab.UberClient"),
        PhoneApp("Lyft", "com.zimride.instant"),
        PhoneApp("Netflix", "com.netflix.Netflix"),
        PhoneApp("ChatGPT", "com.openai.chat"),
        PhoneApp("Claude", "com.anthropic.claude"),
    ]

    /// Passwords and payment cards stay with the user.
    static let offLimits = [PhoneApp("Wallet", "com.apple.Passbook"), PhoneApp("Passwords", "com.apple.Passwords")]

    static func named(_ name: String) -> PhoneApp? {
        let name = name.trimmingCharacters(in: .whitespaces).lowercased()
        return all.first { $0.name.lowercased() == name }
    }
}
