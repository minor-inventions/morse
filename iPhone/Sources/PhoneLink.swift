import Foundation
import MorseDevice

/// A verified connection to this iPhone's own developer services, through the local VPN.
// @unchecked: calls are made one after another, off the main thread, and each holds a reference until it returns.
final class PhoneLink: @unchecked Sendable {
    enum Image: Int32 { case unknown, ready, absent, installed, developerModeOff }
    struct Stop: Error { let stage: Int32, rejected: Bool }

    private let phone: OpaquePointer

    private init(_ phone: OpaquePointer) { self.phone = phone }
    deinit {
        nonisolated(unsafe) let phone = phone
        DispatchQueue.global(qos: .userInitiated).async { morse_phone_close(phone) }
    }

    static func open(_ pairing: Data) async throws -> PhoneLink {
        // The port is nearly always this one. If something else has it, look for where iOS went.
        let usual: UInt16 = 49152
        do { return try await open(pairing, on: usual) } catch let stop as Stop {
            if stop.rejected || Task.isCancelled { throw stop }
            var port = usual
            if stop.stage == 2 || stop.stage == 3 {
                port = await offMain { morse_phone_find(32_000) }
                guard port != 0 else { throw stop }
            }
            // It can go quiet right after the VPN comes up. Nothing has been changed, so ask once more.
            try await Task.sleep(for: .seconds(1))
            return try await open(pairing, on: port)
        }
    }

    private static func open(_ pairing: Data, on port: UInt16) async throws -> PhoneLink {
        try await offMain {
            var (stage, rejected) = (Int32(0), Int32(0))
            let phone = pairing.withUnsafeBytes {
                morse_phone_open(port, $0.bindMemory(to: UInt8.self).baseAddress, $0.count, &stage, &rejected)
            }
            guard let phone else { throw Stop(stage: stage, rejected: rejected == 1) }
            return PhoneLink(phone)
        }
    }

    func image() async -> Image { await offMain { Image(rawValue: morse_image_status(self.phone)) ?? .unknown } }

    /// What Apple needs to sign the image for this iPhone.
    func request(for files: URL) async -> Data? {
        await offMain {
            var request = MorseBytes()
            return morse_image_request(self.phone, files.path, &request) == 1 ? Data(request) : nil
        }
    }

    func install(_ files: URL, ticket: Data) async -> Bool {
        await offMain {
            ticket.withUnsafeBytes {
                morse_image_install(self.phone, files.path, $0.bindMemory(to: UInt8.self).baseAddress, $0.count) > 0
            }
        }
    }
}

extension Data {
    /// Takes over what the library returned.
    init(_ bytes: MorseBytes) {
        self = bytes.bytes.map { Data(bytes: $0, count: bytes.count) } ?? Data()
        morse_bytes_free(bytes)
    }
}

/// The library's calls block, so they never run on the main thread or Swift's own.
func offMain<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value) async throws -> Value {
    try await withCheckedThrowingContinuation { done in
        DispatchQueue.global(qos: .userInitiated).async { done.resume(with: Result(catching: work)) }
    }
}
func offMain<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
    await withCheckedContinuation { done in
        DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: work()) }
    }
}
