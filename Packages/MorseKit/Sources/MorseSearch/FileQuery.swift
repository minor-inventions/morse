import Foundation

/// What someone typed into search, split into words, a kind of file and dates.
struct FileQuery {
    static let fileKinds = [
        "project": "project", "projects": "project", "repo": "project", "repository": "project",
        "folder": "folder", "folders": "folder", "pdf": "pdf", "pdfs": "pdf",
        "document": "document", "documents": "document", "file": "file", "files": "file",
    ]
    static let imageWords: Set<String> = [
        "photo", "photos", "picture", "pictures", "image", "images", "screenshot", "screenshots",
    ]
    static let mediaWords = [
        "video": "video", "videos": "video", "clip": "video", "clips": "video", "movie": "video", "movies": "video",
        "audio": "audio", "podcast": "audio", "podcasts": "audio", "recording": "media", "recordings": "media",
    ]
    let terms: [String]
    let kind: String?
    let dates: DateInterval?

    /// An ASCII letter or digit.
    static func isWord(_ byte: UInt8) -> Bool {
        48...57 ~= byte || 65...90 ~= byte || 97...122 ~= byte
    }

    static func words(_ text: String) -> [String] {
        // Folding plain ASCII only lowercases it. Skip Foundation: ranking does this for every match.
        if text.utf8.allSatisfy({ $0 < 128 }) {
            return text.utf8.split { !isWord($0) }.map { String(decoding: $0, as: UTF8.self).lowercased() }
        }
        return text.folding(
            options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")
        )
        .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    init(_ text: String, now: Date = Date(), calendar: Calendar = .current) {
        var words = Self.words(text)
        var range: DateInterval?
        for (phrase, unit, delta) in [
            ("last month", Calendar.Component.month, -1), ("this month", .month, 0),
            ("last week", .weekOfYear, -1), ("this week", .weekOfYear, 0),
            ("yesterday", .day, -1), ("today", .day, 0),
        ] {
            let suffix = phrase.split(separator: " ").map(String.init)
            guard words.suffix(suffix.count).elementsEqual(suffix),
                let date = calendar.date(byAdding: unit, value: delta, to: now)
            else { continue }
            range = calendar.dateInterval(of: unit, for: date)
            words.removeLast(suffix.count)
            break
        }
        dates = range
        var kinds = Self.fileKinds
        for word in Self.imageWords { kinds[word] = word.hasPrefix("screenshot") ? "screenshot" : "image" }
        var mediaKinds = Self.mediaWords
        // A meeting is a topic in “meeting notes” and a recording in “the meeting where we discussed…”.
        if words.contains("where") || words.contains("discussed") {
            mediaKinds["meeting"] = "media"
            mediaKinds["meetings"] = "media"
        }
        // Only the subject selects the type. A recording about a project is still a recording.
        let subject = words.prefix {
            !["about", "where", "showing", "of", "named", "called", "containing", "with"].contains($0)
        }
        let media = subject.compactMap { mediaKinds[$0] }.first
        if let last = subject.last, let explicit = Self.fileKinds[last], explicit != "file" {
            kind = explicit
        } else if subject.joined(separator: " ").contains("screen recording") {
            kind = "video"
        } else if subject.contains("voice") && (subject.contains("memo") || subject.contains("memos")) {
            kind = "audio"
        } else {
            kind = media ?? subject.compactMap { kinds[$0] }.first
        }
        let filler: Set<String> = [
            "my", "the", "a", "an", "that", "about", "with", "from", "named", "called", "containing", "for",
            "i", "was", "working", "on", "edited", "yesterday", "modified", "recent", "latest",
        ]
        let visual = kind == "image" || kind == "screenshot"
        let timed = kind == "media" || kind == "audio" || kind == "video"
        if timed {
            for phrase in ["screen recording", "screen recordings", "voice memo", "voice memos"] {
                let pair = Self.words(phrase)
                if let i = words.indices.first(where: { words[$0...].starts(with: pair) }) {
                    words.removeSubrange(i..<(i + 2))
                }
            }
            words.removeAll {
                mediaKinds[$0] != nil
                    || ["where", "we", "they", "talk", "talked", "discussed", "in", "of", "showing"].contains($0)
            }
        }
        terms = words.filter {
            (timed || kinds[$0] == nil) && !filler.contains($0)
                && !(visual && ["of", "showing", "saying", "says"].contains($0))
        }
    }

    var mediaOnly: Bool { kind == "media" || kind == "video" || kind == "audio" }

    func accepts(_ item: FileRow) -> Bool {
        switch kind {
        case "file" where item.isFolder: return false
        case "folder" where !item.isFolder: return false
        case "document" where item.kind != "document" && item.kind != "pdf": return false
        case "image": if !item.isImage { return false }
        case "media": if !item.isMedia { return false }
        case "project", "pdf", "screenshot", "audio", "video": if item.kind != kind { return false }
        default: break
        }
        guard let dates else { return true }
        return (item.isPhoto ? [item.date] : [item.modified, item.used]).contains {
            dates.start.timeIntervalSince1970 <= $0 && $0 < dates.end.timeIntervalSince1970
        }
    }
}
