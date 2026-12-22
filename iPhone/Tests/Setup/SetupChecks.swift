import Foundation
import MorseModelCore

/// Answers from a list, and remembers what was asked.
private actor Mirror: HTTP {
    private let answer: @Sendable (URLRequest) -> (Data, Int)
    private(set) var asked: [URL] = []

    init(_ answer: @escaping @Sendable (URLRequest) -> (Data, Int)) { self.answer = answer }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        asked.append(request.url!)
        let (data, status) = answer(request)
        return (data, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

/// Sums 16-bit words the way IP and TCP do. Zero over a packet whose checksum is right.
private func checksum(_ bytes: [UInt8]) -> UInt16 {
    var sum = stride(from: 0, to: bytes.count, by: 2).reduce(0) {
        $0 + Int(bytes[$1]) << 8 + ($1 + 1 < bytes.count ? Int(bytes[$1 + 1]) : 0)
    }
    while sum > 0xffff { sum = sum & 0xffff + sum >> 16 }
    return ~UInt16(sum)
}

private func tcp(_ bytes: [UInt8]) -> [UInt8] {
    Array(bytes[12..<20]) + [0, 6, UInt8((bytes.count - 20) >> 8), UInt8((bytes.count - 20) & 0xff)] + bytes[20...]
}

private func packet(from source: UInt16 = 49825, to target: UInt16 = 49152, saying payload: [UInt8] = []) -> [UInt8] {
    func halves(_ value: UInt16) -> [UInt8] { [UInt8(value >> 8), UInt8(value & 0xff)] }
    var bytes: [UInt8] = [0x45, 0] + halves(UInt16(40 + payload.count)) + [0, 0, 0x40, 0, 64, 6, 0, 0]
    bytes += [10, 7, 0, 2, 10, 7, 0, 1] + halves(source) + halves(target) + [UInt8](repeating: 0, count: 8)
    bytes += [0x50, 0x18, 0xff, 0xff, 0, 0, 0, 0] + payload
    bytes.replaceSubrange(10..<12, with: halves(checksum(Array(bytes[..<20]))))
    bytes.replaceSubrange(36..<38, with: halves(checksum(tcp(bytes))))
    return bytes
}

private func checkRoute() {
    for sent in [packet(), packet(from: 49152, to: 49825, saying: [1, 2, 3]), packet(to: 65535)] {
        let back = [UInt8](LoopRoute.turnBack(Data(sent))!)
        precondition(Array(back[12..<20]) == [10, 7, 0, 1, 10, 7, 0, 2] && Array(back[20...]) == Array(sent[20...]))
        precondition(checksum(Array(back[..<20])) == 0 && checksum(tcp(back)) == 0)
    }
    // A slice of a larger buffer doesn't start at zero.
    precondition(LoopRoute.turnBack((Data([9, 9]) + Data(packet())).dropFirst(2)) != nil)
    func changed(_ index: Int, _ value: UInt8) -> [UInt8] {
        var bytes = packet()
        bytes[index] = value
        return bytes
    }
    let refused = [
        [], Array(packet().dropLast()), changed(0, 0x60), changed(9, 17), changed(6, 0x20), changed(15, 9),
        changed(19, 8), packet(to: 443), packet(to: 62078), packet(from: 80),
    ]
    for bytes in refused { precondition(LoopRoute.turnBack(Data(bytes)) == nil) }
}

private func checkDownload() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "morse-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }

    // Both places send something else: nothing is kept.
    let wrong = Mirror { _ in (Data("not it".utf8), 200) }
    do {
        _ = try await DeveloperImage(http: wrong, folder: folder).download()
        preconditionFailure("Kept a file that didn't match")
    } catch is SetupFailure {}
    let hosts = await wrong.asked.map { $0.host()! }
    precondition(hosts == ["raw.githubusercontent.com", "cdn.jsdelivr.net"])
    let kept = try FileManager.default.contentsOfDirectory(atPath: folder.path)
    precondition(kept.isEmpty)

    // Given the real files, they come from the second place when the first is blocked, and only once.
    guard let real = ProcessInfo.processInfo.environment["MORSE_IMAGE"].map({ URL(filePath: $0) }) else { return }
    let second = Mirror { request in
        guard request.url!.host() == "cdn.jsdelivr.net" else { return (Data(), 403) }
        return (try! Data(contentsOf: real.appending(path: request.url!.lastPathComponent)), 200)
    }
    for _ in 0..<2 { _ = try await DeveloperImage(http: second, folder: folder).download() }
    let count = await second.asked.count
    precondition(count == DeveloperImage.files.count * 2)
}

private func checkSignature() async throws {
    func reply(_ fields: [String: Any]) -> Data {
        try! Data("STATUS=0&MESSAGE=SUCCESS&REQUEST_STRING=".utf8)
            + PropertyListSerialization.data(fromPropertyList: fields, format: .xml, options: 0)
    }
    precondition(DeveloperImage.ticket(in: reply(["Cryptex1,Ticket": Data([1, 2])])) == Data([1, 2]))
    precondition(DeveloperImage.ticket(in: reply(["ApImg4Ticket": Data([3])])) == Data([3]))
    precondition(DeveloperImage.ticket(in: reply(["Other": Data([3])])) == nil)
    // Apple's own words can describe the phone, so only the number is shown.
    let refusal = "STATUS=94&MESSAGE=This device isn't eligible for the requested build."
    for (body, code, detail) in [
        (refusal, 200, "STATUS=94"), ("<html>Busy</html>", 503, "HTTP 503"),
        ("STATUS=0&MESSAGE=SUCCESS&", 200, "HTTP 200"), ("STATUS=no&", 200, "HTTP 200"),
    ] {
        let apple = Mirror { _ in (Data(body.utf8), code) }
        do {
            _ = try await DeveloperImage(http: apple, folder: .temporaryDirectory).sign(Data("request".utf8))
            preconditionFailure("Took \(body) for a signature")
        } catch let failure as SetupFailure { precondition(failure.detail == detail) }
    }
}

@main enum SetupChecks {
    static func main() async throws {
        checkRoute()
        try await checkDownload()
        try await checkSignature()
        print("Local VPN, download and signature checks passed")
    }
}
