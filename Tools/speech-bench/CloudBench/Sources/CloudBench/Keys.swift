import Foundation
import Synchronization

/// Where each provider's key comes from: an environment variable Savi sets, else a Keychain
/// item he stored himself with `security add-generic-password` (the line `storeCommand`
/// prints). Keys are only ever put in request headers or the first message of a socket. They
/// are never printed, logged or written to a file: every error passes through `Redaction`.
public struct Keys: Sendable {
    /// The Keychain service every bench key is stored under, as Deepgram's always was.
    public static let service = "fyi.savi.morse.bench"

    private let environment: [String: String]
    private let keychain: (@Sendable (String) -> String?)?

    /// `keychain: nil` reads environment variables only (`--no-keychain`, and every test).
    public init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        keychain: (@Sendable (String) -> String?)? = Keys.securityTool
    ) {
        self.environment = environment
        self.keychain = keychain
    }

    /// The key for `account`, from `$env` first, then the Keychain. Registered with
    /// `Redaction` before it's returned, so no error can ever show it.
    public func key(account: String, env: String) -> String? {
        let found: String? =
            if let value = environment[env]?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                value
            } else {
                keychain?(account)
            }
        if let found { Redaction.register(found) }
        return found
    }

    /// The command Savi runs in his own terminal to store a key. `-w` last, with no value,
    /// makes `security` ask for it, so the key never lands in his shell history.
    public static func storeCommand(account: String) -> String {
        "security add-generic-password -U -s \(service) -a \(account) -w"
    }

    /// Reads one item through `/usr/bin/security`. An item that tool stored lists it as a
    /// trusted app, so reading it back this way never shows a Keychain prompt (reading it
    /// from this binary would, after every rebuild). A missing item is just `nil`.
    @Sendable public static func securityTool(_ account: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = ["find-generic-password", "-s", service, "-a", account, "-w"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        let key = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return key.isEmpty ? nil : key
    }
}

/// Every key the bench has loaded, so any text about to be shown can have them cut out.
public enum Redaction {
    private static let secrets = Mutex<[String]>([])

    public static func register(_ secret: String) {
        guard secret.count >= 4 else { return }
        secrets.withLock { list in
            // The key as sent in Basic auth too. No adapter puts a key in a URL.
            let forms = [secret, Data(secret.utf8).base64EncodedString()]
            for form in forms where !list.contains(form) { list.append(form) }
        }
    }

    /// `text` with every registered key replaced by `[key]`.
    public static func scrub(_ text: String) -> String {
        secrets.withLock { list in
            list.sorted { $0.count > $1.count }.reduce(text) { $0.replacingOccurrences(of: $1, with: "[key]") }
        }
    }
}

/// A provider's error, already scrubbed of keys. Server bodies are cut to 300 characters.
public struct CloudFailure: Error, CustomStringConvertible, Sendable {
    public let description: String
    static let retentionRefusal = "zero_retention_not_allowed"
    private(set) var refusedZeroRetention = false

    init(_ description: String, providerCode: String?) {
        self.init(description)
        refusedZeroRetention = providerCode == Self.retentionRefusal
    }

    public init(_ description: String) {
        self.description = Redaction.scrub(description)
    }

    /// An HTTP error reply: status, and what the server said about it.
    public init(provider: String, status: Int, body: Data) {
        // streamLines retains at most 2,000 bytes. At that size the body may end
        // midway through a key, so never quote it. Scrub complete replies before clipping.
        let text: String
        if body.count >= 2000 {
            text = "[body omitted]"
        } else {
            text = Redaction.scrub(String(decoding: body, as: UTF8.self))
                .replacingOccurrences(of: "\n", with: " ")
        }
        let hint =
            switch status {
            case 401, 403: " (check the key, and that the plan includes this model)"
            case 402: " (out of credit)"
            case 429: " (rate limited)"
            default: ""
            }
        self.init("\(provider): HTTP \(status)\(hint): \(String(text.prefix(300)))")
        if status == 403, let reply = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
            let detail = reply["detail"] as? [String: Any]
        {
            refusedZeroRetention = detail["status"] as? String == Self.retentionRefusal
        }
    }
}
