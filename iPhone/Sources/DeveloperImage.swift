import CryptoKit
import Foundation
import MorseModelCore

/// Apple's developer image, which has the tools Morse uses to tap and type. Xcode normally installs it.
/// These are the files in Xcode 27.3 (27C47), from a public mirror. Anything else is refused.
struct DeveloperImage {
    struct File { let name, sha256: String }

    static let files = [
        File(name: "BuildManifest.plist", sha256: "82dfaea6380c3c4e4c9f2d367b0f8524d3ccf3669ad5ce7d4a4f84b9daed61cb"),
        File(name: "Image.dmg", sha256: "e4b0de4bdf85edaacd01da60813e19aace08c727acb4ceb0e5309c7a3d2d8cea"),
        File(
            name: "Image.dmg.cryptex_info", sha256: "d4cc2a0ac05e7df055e508a121188f046e0c811fb51df3196b47fa6d27631dfc"),
        File(name: "Image.dmg.root_hash", sha256: "757685da3dbc0d572682359ae9fb6ddcc53bf46f9af178359d55a03c6d40f500"),
        File(name: "Image.dmg.trustcache", sha256: "d679b8aba65c3b38a0effb50c6e64865bcf83501bf614e212bd1343731b540ba"),
    ]
    private static let commit = "03e4af735b4aed4139404f1ca3ad708033abca5a"
    private static let path = "PersonalizedImages/Xcode_iOS_DDI_Cryptex"
    /// The same files from two places, as some networks block one.
    static let mirrors = [
        "https://raw.githubusercontent.com/doronz88/DeveloperDiskImage/\(commit)/\(path)/",
        "https://cdn.jsdelivr.net/gh/doronz88/DeveloperDiskImage@\(commit)/\(path)/",
    ]

    let http: any HTTP
    let folder: URL

    /// The folder with every file in it. They're kept, because iOS drops the image when it restarts.
    func download() async throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in Self.files {
            let place = folder.appending(path: file.name)
            if let saved = try? Data(contentsOf: place), Self.matches(saved, file) { continue }
            try await fetch(file).write(to: place, options: .atomic)
        }
        return folder
    }

    private func fetch(_ file: File) async throws -> Data {
        for mirror in Self.mirrors {
            try Task.checkCancellation()
            guard let url = URL(string: mirror + file.name) else { continue }
            let request = URLRequest(url: url, timeoutInterval: 30)  // guard-ok: setup's download, in the privacy list
            guard let (data, reply) = try? await http.send(request), reply.statusCode == 200, Self.matches(data, file)
            else { continue }
            return data
        }
        try Task.checkCancellation()
        throw SetupFailure("Couldn’t download Apple’s developer tools. Check your internet connection and try again.")
    }

    /// Apple signs the image for one iPhone until it restarts.
    func sign(_ request: Data) async throws -> Data {
        var post = URLRequest(  // guard-ok: setup's signature, in the privacy list
            url: URL(string: "https://gs.apple.com/TSS/controller?action=2")!, timeoutInterval: 30)
        post.httpMethod = "POST"
        post.httpBody = request
        post.setValue("text/xml; charset=\"utf-8\"", forHTTPHeaderField: "Content-Type")
        post.setValue("InetURL/1.0", forHTTPHeaderField: "User-Agent")
        let (reply, http): (Data, HTTPURLResponse)
        do { (reply, http) = try await self.http.send(post) } catch {
            try Task.checkCancellation()
            throw SetupFailure("Couldn’t reach Apple to approve its developer tools. Try again.", error)
        }
        guard let ticket = Self.ticket(in: reply) else {
            let start = String(decoding: reply.prefix(20), as: UTF8.self)
            guard let status = start.firstMatch(of: /^STATUS=([1-9]\d*)&/) else {
                throw SetupFailure(
                    "Couldn’t get Apple’s approval for its developer tools. Try again.",
                    detail: "HTTP \(http.statusCode)")
            }
            throw SetupFailure(
                "Apple didn’t approve its developer tools for this iPhone.", detail: "STATUS=\(status.1)")
        }
        return ticket
    }

    static func matches(_ data: Data, _ file: File) -> Bool {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == file.sha256
    }

    static func ticket(in reply: Data) -> Data? {
        let success = Data("STATUS=0&MESSAGE=SUCCESS&REQUEST_STRING=".utf8)
        guard reply.starts(with: success) else { return nil }
        let plist = try? PropertyListSerialization.propertyList(from: reply.dropFirst(success.count), format: nil)
        let fields = plist as? [String: Any]
        return (fields?["Cryptex1,Ticket"] ?? fields?["ApImg4Ticket"]) as? Data
    }
}

/// Why setup stopped, and what to do about it.
struct SetupFailure: Error, Equatable {
    let message: String
    /// A code for whoever looks into it. Never anything the phone or a server said.
    var detail = ""

    init(_ message: String, detail: String = "") { (self.message, self.detail) = (message, detail) }
    init(_ message: String, _ error: (any Error)?) {
        self.init(message, detail: error.map { "\(($0 as NSError).domain) \(($0 as NSError).code)" } ?? "")
    }
}
