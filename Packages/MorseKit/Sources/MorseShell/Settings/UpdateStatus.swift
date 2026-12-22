import Foundation
import MorseCore

/// Which feed a release build follows. Stable is the default; prereleases are opt-in.
public enum UpdateChannel: String, Sendable {
    case stable, beta, development

    public var name: String { rawValue.capitalized }
}

/// What Settings → Updates says about this build. A stable release is a beta published
/// again unchanged, so a build can't tell which one it is: it shows its build number and
/// the channel the person follows.
public struct UpdateStatus: Sendable, Equatable {
    /// "0.4.0 (286)" for a release, "0.4.0" for a build made on this Mac.
    public let version: String
    /// `nil` for a build made on this Mac, which never checks.
    public let channel: UpdateChannel?
    /// Picked Stable while still running the beta it left.
    public let staysOnBeta: Bool
    private let build: String

    public init(
        feed: UpdateFeed, shortVersion: String?, build: String?, beta: Bool, leftBetaAt: String?,
        development: Bool = false
    ) {
        let short = shortVersion ?? "?"
        let number = Self.buildNumber(build ?? "")
        self.build = number
        if feed.isConfigured {
            version = number.isEmpty ? short : "\(short) (\(number))"
            channel = feed.selectedChannel(beta: beta, development: development)
        } else {
            version = short
            channel = nil
        }
        staysOnBeta = channel == .stable && leftBetaAt != nil && leftBetaAt == build
    }

    /// Stable can run the exact same build as Beta, even immediately after leaving it.
    public func offersClaudeCode(launch: AppLaunch, debug: Bool, testing: Bool) -> Bool {
        guard !testing else { return false }
        return debug ? launch == .standalone : launch == .installed && (channel == .beta || channel == .development)
    }

    /// The Settings row: "0.4.0 (286) · Beta".
    public var summary: String {
        guard let channel else { return version }
        return "\(version) · \(channel.name)"
    }

    public var stayNote: String {
        "You’ll stay on beta \(build) until a newer stable release is out."
    }

    /// The build to remember on leaving Beta, or `nil` if it can't be a beta: it was
    /// already running when the person joined, and no beta arrived since. Without a
    /// record of joining (an older Morse, or a beta installed by hand), assume a beta.
    public static func leavingBeta(build: String?, joinedAt: String?) -> String? {
        guard let build, build != joinedAt else { return nil }
        return build
    }

    /// "286.1" → "286": the part after the dot only orders rebuilds of one commit.
    public static func buildNumber(_ build: String) -> String {
        String(build.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
    }
}

/// The last update check, as Settings → Updates reports it.
public enum UpdateCheck: Sendable, Equatable {
    case idle(last: Date?)
    case checking
    case failed

    public func text(now: Date = .now, calendar: Calendar = .current) -> String {
        switch self {
        case .checking: return "Checking…"
        case .failed: return "Couldn’t reach the update server. Try again later."
        case .idle(nil): return "Not checked yet."
        case .idle(let last?):
            let time = Self.time(last, calendar: calendar)
            if calendar.isDate(last, inSameDayAs: now) { return "Last checked today at \(time)." }
            if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
                calendar.isDate(last, inSameDayAs: yesterday)
            {
                return "Last checked yesterday at \(time)."
            }
            let day = last.formatted(
                Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone)
                    .month(.abbreviated).day())
            return "Last checked \(day) at \(time)."
        }
    }

    static func time(_ date: Date, calendar: Calendar) -> String {
        date.formatted(
            Date.FormatStyle(
                date: .omitted, time: .shortened, locale: calendar.locale ?? .current, calendar: calendar,
                timeZone: calendar.timeZone))
    }

    /// Whether a finished check couldn't reach or read the feed. "No update" and a
    /// cancelled install are ordinary endings, not failures.
    public static func failed(domain: String?, code: Int) -> Bool {
        switch domain {
        case nil: false
        case NSURLErrorDomain: true
        // Sparkle's SUAppcastParseError, SUAppcastError and SUDownloadError (SUErrors.h).
        case "SUSparkleErrorDomain": [1000, 1002, 2001].contains(code)
        default: false
        }
    }
}
