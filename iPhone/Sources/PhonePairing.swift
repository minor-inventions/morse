import Foundation
import MorseDevice
import UIKit

/// Offers this iPhone a computer to pair with, and waits for the user to choose it in Settings.
/// Adapted from Mobile Dive (MIT, iPhone/Device/licenses/mobile-dive.txt).
@MainActor final class PhonePairing: NSObject, @MainActor NetServiceDelegate {
    private var done: CheckedContinuation<Data, any Error>?
    private var service: NetService?
    private var listener: (any DispatchSourceRead)?
    private var client: Int32 = -1
    private var time: BackgroundTime?
    private var clock: Task<Void, Never>?

    /// The pairing to keep. Runs behind Settings for up to four minutes.
    func run() async throws -> Data {
        let time = BackgroundTime("Pair this iPhone") { [weak self] _ in self?.finish(.failure(Self.late)) }
        self.time = time
        defer { time.end() }
        clock = Task { [weak self] in
            await time.extend("Settings › Privacy & Security › Developer Mode")
            for _ in 0..<240 {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                time.advance()
            }
            self?.finish(.failure(Self.late))
        }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            let host = try await offMain { try Host() }
            return try await withCheckedThrowingContinuation { done in
                self.done = done
                do { try offer(host) } catch { finish(.failure(error)) }
            }
        } onCancel: {
            Task { @MainActor in self.finish(.failure(CancellationError())) }
        }
    }

    private func offer(_ host: Host) throws {
        try Task.checkCancellation()
        let (socket, port) = try Self.listen()
        let listener = DispatchSource.makeReadSource(fileDescriptor: socket, queue: .main)
        self.listener = listener
        listener.setCancelHandler { close(socket) }
        listener.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.answer(socket, host) }
        }
        listener.resume()
        let service = NetService(
            domain: "local.", type: "_remotepairing-pairable-host._tcp.", name: host.name, port: Int32(port))
        self.service = service
        service.delegate = self
        service.includesPeerToPeer = false
        service.setTXTRecord(host.records)
        service.publish(options: .noAutoRename)
    }

    private func answer(_ socket: Int32, _ host: Host) {
        let client = accept(socket, nil, nil)
        guard client >= 0 else { return }
        // Only this iPhone's own Settings.
        guard done != nil, self.client < 0, OwnAddresses.bothEnds(of: client) else {
            close(client)
            return
        }
        self.client = client
        stopOffering()
        Task {
            let pairing = await offMain { host.pair(client) }
            finish(pairing.map(Result.success) ?? .failure(Self.declined))
            close(client)
            self.client = -1
        }
    }

    func netService(_ sender: NetService, didNotPublish error: [String: NSNumber]) {
        finish(
            .failure(
                SetupFailure("Turn on Local Network for Morse in Settings → Apps → Morse, then try again.")))
    }

    private func stopOffering() {
        service?.delegate = nil
        service?.stop()
        service = nil
        listener?.cancel()
        listener = nil
    }

    private func finish(_ result: Result<Data, any Error>) {
        clock?.cancel()
        stopOffering()
        // Ends a pairing under way. Its own task closes it.
        if client >= 0 { shutdown(client, SHUT_RDWR) }
        done?.resume(with: result)
        done = nil
    }

    private static let late = SetupFailure(
        "Pairing timed out. Try again, then go straight to Settings → Privacy & Security → Developer Mode.")
    private static let declined = SetupFailure("Pairing didn’t finish. Try again and choose Morse in Developer Mode.")

    private static func listen() throws -> (socket: Int32, port: UInt16) {
        let listener = socket(AF_INET6, SOCK_STREAM, IPPROTO_TCP)
        var (both, size) = (Int32(0), socklen_t(MemoryLayout<sockaddr_in6>.size))
        var address = sockaddr_in6()
        address.sin6_len = UInt8(size)
        address.sin6_family = sa_family_t(AF_INET6)
        let ready = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                setsockopt(listener, IPPROTO_IPV6, IPV6_V6ONLY, &both, socklen_t(MemoryLayout<Int32>.size)) == 0
                    && fcntl(listener, F_SETFL, O_NONBLOCK) == 0 && bind(listener, $0, size) == 0
                    && getsockname(listener, $0, &size) == 0 && Darwin.listen(listener, 4) == 0
            }
        }
        guard ready else {
            let code = errno
            if listener >= 0 { close(listener) }
            throw SetupFailure(
                "Couldn’t start pairing. Close and reopen Morse, then try again.",
                POSIXError(.init(rawValue: code) ?? .EIO))
        }
        return (listener, UInt16(bigEndian: address.sin6_port))
    }
}

/// The computer Morse poses as, for one pairing.
// @unchecked: the library uses it from one call at a time, and each holds a reference until it returns.
private final class Host: @unchecked Sendable {
    private let host: OpaquePointer
    let name: String
    let records: Data

    init() throws {
        var (service, txt) = (MorseBytes(), MorseBytes())
        guard let host = morse_host_new("Morse", &service, &txt) else {
            throw SetupFailure("Couldn’t start pairing. Close and reopen Morse, then try again.")
        }
        self.host = host
        name = String(decoding: Data(service), as: UTF8.self)
        let fields = try? PropertyListDecoder().decode([String: String].self, from: Data(txt))
        records = NetService.data(fromTXTRecord: (fields ?? [:]).mapValues { Data($0.utf8) })
    }
    deinit { morse_host_free(host) }

    func pair(_ connection: Int32) -> Data? {
        var pairing = MorseBytes()
        return morse_host_accept(host, connection, &pairing) == 1 ? Data(pairing) : nil
    }
}
