// PROTOTYPE, spike/mail-search only. Never merge.
// Question: can Morse find the right message in Apple Mail quickly without Full Disk Access?
// Runs inside the signed Morse Dev build when launched with MORSE_MAIL_SPIKE=<out.json>.
// Records only counts, timings, booleans and attribute NAMES. Never a subject, sender,
// address, body or message ID: those stay in memory and are used only as query terms.
// MORSE_MAIL_SPIKE_ASK_MAIL=1 also talks to Mail through Apple Events (launches it).
#if DEBUG
    import AppKit
    import CoreServices
    import Foundation

    enum MailSearchSpike {
        static func startIfAsked() {
            let env = ProcessInfo.processInfo.environment
            guard let out = env["MORSE_MAIL_SPIKE"] else { return }
            let askMail = env["MORSE_MAIL_SPIKE_ASK_MAIL"] == "1"
            DispatchQueue.global(qos: .userInitiated).async {
                var r: [String: Any] = [:]
                r["fullDiskAccessProbe"] = fdaProbe()
                r["spotlight"] = spotlight()
                if askMail { r["appleScript"] = appleScript(targets: lastTargets) }
                let data = try? JSONSerialization.data(withJSONObject: r, options: [.prettyPrinted, .sortedKeys])
                try? data?.write(to: URL(fileURLWithPath: out))
            }
        }

        // MARK: Full Disk Access probe: protected paths only FDA can open.
        static func fdaProbe() -> [String: String] {
            let home = NSHomeDirectory()
            var r: [String: String] = [:]
            for (key, path) in [
                ("listLibraryMail", home + "/Library/Mail"),
                ("listMailContainer", home + "/Library/Containers/com.apple.mail/Data"),
                ("listSafari", home + "/Library/Safari"),
            ] {
                do {
                    _ = try FileManager.default.contentsOfDirectory(atPath: path)
                    r[key] = "allowed"
                } catch { r[key] = "denied: \((error as NSError).code)" }
            }
            let fd = open("/Library/Application Support/com.apple.TCC/TCC.db", O_RDONLY)
            r["openSystemTCCdb"] = fd >= 0 ? "allowed" : "denied: errno \(errno)"
            if fd >= 0 { close(fd) }
            return r
        }

        // MARK: Spotlight
        struct Target {
            let path: String
            let sender: String?
            let words: [String]
            let date: Date?
            let messageID: String?
        }
        nonisolated(unsafe) static var lastTargets: [Target] = []

        static func mdQuery(_ q: String) -> (ms: Double, items: [MDItem]) {
            let t0 = DispatchTime.now()
            guard let query = MDQueryCreate(kCFAllocatorDefault, q as CFString, nil, nil) else { return (-1, []) }
            MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue))
            let n = MDQueryGetResultCount(query)
            var items: [MDItem] = []
            for i in 0..<n {
                if let p = MDQueryGetResultAtIndex(query, i) {
                    items.append(Unmanaged<MDItem>.fromOpaque(p).takeUnretainedValue())
                }
            }
            let ms = Double(DispatchTime.now().uptimeNanoseconds - t0.uptimeNanoseconds) / 1e6
            return (ms, items)
        }

        static func attr(_ item: MDItem, _ name: String) -> Any? { MDItemCopyAttribute(item, name as CFString) }

        static func stats(_ xs: [Double]) -> [String: Any] {
            let s = xs.sorted()
            guard !s.isEmpty else { return ["runs": 0] }
            return ["runs": s.count, "medianMs": s[s.count / 2], "maxMs": s.last!, "minMs": s.first!]
        }

        static func spotlight() -> [String: Any] {
            var r: [String: Any] = [:]
            let broad = #"kMDItemContentType == "com.apple.mail.emlx""#
            var broadTimes: [Double] = []
            var items: [MDItem] = []
            for _ in 0..<3 {
                let (ms, it) = mdQuery(broad)
                broadTimes.append(ms)
                items = it
            }
            r["allMailCount"] = items.count
            r["allMailQuery"] = stats(broadTimes)
            let anyEmail = mdQuery(#"kMDItemContentTypeTree == "public.email-message""#)
            r["anyEmailMessageCount"] = anyEmail.items.count
            // Control: Spotlight works at all for this process.
            let control = mdQuery(#"kMDItemContentType == "com.apple.application-bundle""#)
            r["controlAppBundleCount"] = control.items.count
            r["controlAppBundleMs"] = control.ms

            // NSMetadataQuery too (the API the plan named), asynchronous on the main run loop.
            r["nsMetadataQuery"] = nsMetadata(broad)

            // Attribute names that come back (names only).
            var names: [String: Int] = [:]
            for item in items.prefix(50) {
                for n in (MDItemCopyAttributeNames(item) as? [String]) ?? [] { names[n, default: 0] += 1 }
            }
            r["attributeNamesSeenInFirst50"] = names.keys.sorted()

            // Targeted queries: pick up to 5 random recent messages, rebuild a query from their
            // own sender, two subject words and day, and check the right one comes back.
            let pool = items.shuffled().prefix(5)
            var targets: [Target] = []
            for item in pool {
                guard let path = attr(item, kMDItemPath as String) as? String else { continue }
                let sender = (attr(item, kMDItemAuthorEmailAddresses as String) as? [String])?.first
                let subject = (attr(item, kMDItemSubject as String) as? String) ?? ""
                let words = subject.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                    .map(String.init).filter { $0.count >= 4 }.sorted { $0.count > $1.count }.prefix(2)
                let date = attr(item, kMDItemContentCreationDate as String) as? Date
                let mid = attr(item, "com_apple_mail_messageID") as? String
                targets.append(Target(path: path, sender: sender, words: Array(words), date: date, messageID: mid))
            }
            lastTargets = targets
            var targeted: [Double] = []
            var found = 0, resultCounts: [Int] = []
            for t in targets {
                var parts = [broad]
                if let s = t.sender { parts.append("kMDItemAuthorEmailAddresses == \"\(esc(s))\"cd") }
                for w in t.words { parts.append("kMDItemSubject == \"*\(esc(w))*\"cd") }
                if let d = t.date {
                    let day = Calendar.current.startOfDay(for: d)
                    parts.append("kMDItemContentCreationDate >= $time.iso(\(iso(day)))")
                    parts.append("kMDItemContentCreationDate < $time.iso(\(iso(day.addingTimeInterval(86400))))")
                }
                let q = parts.joined(separator: " && ")
                for _ in 0..<3 {
                    let (ms, it) = mdQuery(q)
                    targeted.append(ms)
                    resultCounts.append(it.count)
                    if it.contains(where: { (attr($0, kMDItemPath as String) as? String) == t.path }) { found += 1 }
                }
            }
            r["targetedQuery"] = stats(targeted)
            r["targetedRightMessageFound"] = "\(found)/\(targeted.count)"
            r["targetedResultCounts"] = resultCounts
            r["targetsWithSender"] = targets.filter { $0.sender != nil }.count
            r["targetsWithMessageID"] = targets.filter { $0.messageID != nil }.count
            return r
        }

        final class Box: @unchecked Sendable { var d: [String: Any] = [:] }
        static func nsMetadata(_ predicate: String) -> [String: Any] {
            let sem = DispatchSemaphore(value: 0)
            let box = Box()
            DispatchQueue.main.async {
                let q = NSMetadataQuery()
                q.predicate = NSPredicate(fromMetadataQueryString: predicate)
                q.searchScopes = [NSMetadataQueryLocalComputerScope]
                let t0 = DispatchTime.now()
                var token: NSObjectProtocol?
                token = NotificationCenter.default.addObserver(
                    forName: .NSMetadataQueryDidFinishGathering, object: q, queue: .main
                ) { _ in
                    q.stop()
                    box.d["count"] = q.resultCount
                    box.d["ms"] = Double(DispatchTime.now().uptimeNanoseconds - t0.uptimeNanoseconds) / 1e6
                    if let token { NotificationCenter.default.removeObserver(token) }
                    sem.signal()
                }
                box.d["started"] = q.start()
            }
            if sem.wait(timeout: .now() + 30) == .timedOut { box.d["timedOut"] = true }
            return box.d
        }

        static func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "*", with: "")
        }
        static func iso(_ d: Date) -> String {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate]
            return f.string(from: d)
        }
        static func asEsc(_ s: String) -> String {
            s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        }

        // MARK: AppleScript through Apple Events, in-process.
        static func run(_ source: String) -> (ms: Double, ok: Bool, value: NSAppleEventDescriptor?, err: Int?) {
            let t0 = DispatchTime.now()
            var errInfo: NSDictionary?
            let v = NSAppleScript(source: source)?.executeAndReturnError(&errInfo)
            let ms = Double(DispatchTime.now().uptimeNanoseconds - t0.uptimeNanoseconds) / 1e6
            return (ms, errInfo == nil, v, errInfo?[NSAppleScript.errorNumber] as? Int)
        }

        static func appleScript(targets: [Target]) -> [String: Any] {
            var r: [String: Any] = [:]
            let wasRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.mail").isEmpty
            r["mailWasRunning"] = wasRunning
            let first = run(#"tell application "Mail" to count of accounts"#)
            r["firstEventMs"] = first.ms
            r["firstEventOK"] = first.ok
            r["firstEventError"] = first.err as Any
            r["accountCount"] = first.value?.int32Value as Any
            let inbox = run(#"tell application "Mail" to count of messages of inbox"#)
            r["inboxCount"] = inbox.value?.int32Value as Any
            r["inboxCountMs"] = inbox.ms

            // Pick targets from Mail itself when Spotlight gave none: up to 5 random inbox
            // messages, read their sender / subject words / message id into memory only.
            var ts = targets.filter { $0.messageID != nil }
            if ts.isEmpty, let n = inbox.value?.int32Value, n > 0 {
                for i in (1...Int(n)).shuffled().prefix(5) {
                    let g = run("""
                        tell application "Mail" to tell message \(i) of inbox
                          return {message id, sender, subject}
                        end tell
                        """)
                    guard let v = g.value, v.numberOfItems == 3 else { continue }
                    let mid = v.atIndex(1)?.stringValue
                    let sender = v.atIndex(2)?.stringValue
                    let subject = v.atIndex(3)?.stringValue ?? ""
                    let words = subject.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                        .map(String.init).filter { $0.count >= 4 }.sorted { $0.count > $1.count }.prefix(2)
                    ts.append(Target(path: "", sender: sender, words: Array(words), date: nil, messageID: mid))
                }
                r["targetsFrom"] = "mail"
            } else { r["targetsFrom"] = "spotlight" }
            r["targetCount"] = ts.count

            var byID: [Double] = [], byIDAll: [Double] = [], whose: [Double] = [], whoseFound = 0
            var reply: [Double] = [], newMsg: [Double] = [], urlOpen: [Double] = []
            for t in ts {
                guard let mid = t.messageID else { continue }
                // 1. message id lookup in the inbox
                let a = run("""
                    tell application "Mail" to return count of (messages of inbox whose message id is "\(asEsc(mid))")
                    """)
                byID.append(a.ms)
                // 1b. message id lookup across every mailbox of every account
                let b = run("""
                    tell application "Mail"
                      repeat with acc in accounts
                        repeat with mb in mailboxes of acc
                          set hits to (messages of mb whose message id is "\(asEsc(mid))")
                          if hits is not {} then return 1
                        end repeat
                      end repeat
                      return 0
                    end tell
                    """)
                byIDAll.append(b.ms)
                // 3. fallback: sender + subject words, the way a user would describe it
                var conds: [String] = []
                if let s = t.sender { conds.append("sender contains \"\(asEsc(s))\"") }
                for w in t.words { conds.append("subject contains \"\(asEsc(w))\"") }
                if !conds.isEmpty {
                    let c = run("""
                        tell application "Mail" to return message id of (messages of inbox whose \(conds.joined(separator: " and ")))
                        """)
                    whose.append(c.ms)
                    if let v = c.value {
                        for i in 0...max(0, v.numberOfItems) where v.atIndex(i)?.stringValue == mid { whoseFound += 1 }
                        if v.stringValue == mid { whoseFound += 1 }
                    }
                }
                // 2. open a reply window, then close it without saving. Never sends.
                let d = run("""
                    tell application "Mail"
                      set m to first message of inbox whose message id is "\(asEsc(mid))"
                      set rep to reply m opening window yes
                      return 1
                    end tell
                    """)
                reply.append(d.ms)
                _ = run("""
                    tell application "Mail"
                      repeat with o in (every outgoing message)
                        close (window of o) saving no
                      end repeat
                    end tell
                    """)
                // 2b. Mail's own deep link, message://<id>
                let enc = mid.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
                let e = run("""
                    tell application "Mail" to open location "message://%3C\(enc)%3E"
                    """)
                urlOpen.append(e.ms)
            }
            for _ in 0..<min(3, max(1, ts.count)) {
                let f = run("""
                    tell application "Mail"
                      set o to make new outgoing message with properties {visible:true, subject:"morse spike"}
                      return 1
                    end tell
                    """)
                newMsg.append(f.ms)
                _ = run("""
                    tell application "Mail"
                      repeat with o in (every outgoing message)
                        close (window of o) saving no
                      end repeat
                    end tell
                    """)
            }
            let left = run(#"tell application "Mail" to count of outgoing messages"#)
            r["outgoingLeftAfterCleanup"] = left.value?.int32Value as Any
            r["lookupByIDInbox"] = stats(byID)
            r["lookupByIDAllMailboxes"] = stats(byIDAll)
            r["whoseSenderSubjectInbox"] = stats(whose)
            r["whoseRightMessageFound"] = "\(whoseFound)/\(whose.count)"
            r["openReplyWindow"] = stats(reply)
            r["newOutgoingMessage"] = stats(newMsg)
            r["openMessageURL"] = stats(urlOpen)
            return r
        }
    }
#endif
