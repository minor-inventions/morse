import MorseModelCore
import Observation
import UIKit

/// Gets Apple's developer tools running on this iPhone without a Mac: pairs it with itself once, then
/// installs Apple's image over a local VPN whenever a restart has removed it.
@Observable @MainActor final class PhoneSetup {
    /// What setup is doing, or waiting for.
    private(set) var step: String?
    /// Waiting for the user to approve Morse in Settings.
    private(set) var pairing = false
    private(set) var failure: SetupFailure?
    /// Nil until Morse has looked.
    private(set) var ready: Bool?
    var needed: Bool { Self.supported && ready == false }

    private var work: Task<Bool, Never>?
    private let keys = Keychain(service: "fyi.savi.morse.phone.dev.pairing")
    private let account = "this-iphone"

    /// Settings can pair an iPhone with itself from iOS 27.
    static var supported: Bool { if #available(iOS 27, *) { true } else { false } }

    func check() async {
        guard work == nil else { return }
        ready = await offMain { PhoneDriver.imageReady() }
    }

    /// `alone` is for a command, which mustn't turn off the user's own VPN.
    @discardableResult func start(alone: Bool = false) -> Task<Bool, Never> {
        if let work { return work }
        failure = nil
        let work = Task {
            defer { (self.work, step, pairing) = (nil, nil, false) }
            do {
                try await run(alone: alone)
                ready = true
                return true
            } catch {
                ready = false
                if !Task.isCancelled {
                    failure = error as? SetupFailure ?? SetupFailure("Setup stopped. Try again.", error)
                }
                return false
            }
        }
        self.work = work
        return work
    }

    func stop() { work?.cancel() }

    /// For a command that needs the tools now. Only does what needs nobody's help.
    /// Empty once they're ready, why they aren't, or nil if this iPhone isn't set up.
    func prepare() async -> String? {
        guard Self.supported else { return nil }
        if await offMain({ PhoneDriver.imageReady() }) { return "" }
        guard keys.contains(account) else { return nil }
        let work = start(alone: true)
        let ready = await withTaskCancellationHandler {
            await work.value
        } onCancel: {
            work.cancel()
        }
        return ready ? "" : failure?.message
    }

    private func run(alone: Bool) async throws {
        step = "Checking"
        if await offMain({ PhoneDriver.imageReady() }) { return }
        guard OwnAddresses.onWiFi else { throw SetupFailure("Join Wi-Fi, then try again.") }
        let saved = try await savedPairing()
        step = "Downloading Apple’s developer tools"
        let image = DeveloperImage(
            http: URLSession.cleanup,  // guard-ok: setup's download, in the privacy list
            folder: .cachesDirectory.appending(path: "DeveloperImage"))
        let files = try await image.download()
        step = "Connecting to this iPhone"
        let route = LocalRoute()
        do {
            try await route.open(replacing: !alone)
            try await install(files, from: image, with: saved)
        } catch {
            await route.close()
            throw error
        }
        await route.close()
        step = "Starting Apple’s developer tools"
        for _ in 0..<30 {
            if await offMain({ PhoneDriver.imageReady() }) { return }
            try await Task.sleep(for: .milliseconds(500))
        }
        throw SetupFailure(
            "Apple’s developer tools are installed but haven’t started. Restart this iPhone, then try again.")
    }

    private func savedPairing() async throws -> Data {
        if let saved = keys.key(for: account).flatMap({ Data(base64Encoded: $0) }) { return saved }
        pairing = true
        step = "Waiting for you to approve Morse"
        let new = try await PhonePairing().run()
        try keys.setKey(new.base64EncodedString(), for: account)
        pairing = false
        // iOS asks about the VPN next, which it only does over Morse.
        step = "Paired"
        while UIApplication.shared.applicationState != .active { try await Task.sleep(for: .milliseconds(200)) }
        return new
    }

    private func install(_ files: URL, from image: DeveloperImage, with pairing: Data) async throws {
        let link: PhoneLink
        do { link = try await PhoneLink.open(pairing) } catch let stop as PhoneLink.Stop {
            if stop.rejected {
                try keys.setKey(nil, for: account)
                throw SetupFailure("iOS no longer recognizes Morse. Set up again to pair this iPhone.")
            }
            throw SetupFailure(
                "Couldn’t reach this iPhone’s controls. Restart it, join Wi-Fi and try again.",
                detail: "stage \(stop.stage)")
        }
        try Task.checkCancellation()
        switch await link.image() {
        case .ready, .installed: return
        case .developerModeOff:
            throw SetupFailure("Turn on Developer Mode in Settings → Privacy & Security, then try again.")
        case .unknown:
            throw SetupFailure(
                "Couldn’t tell what’s installed, so Morse changed nothing. Restart this iPhone and try again.")
        case .absent: break
        }
        step = "Getting Apple’s approval"
        guard let request = await link.request(for: files) else {
            throw SetupFailure("iOS didn’t say what Apple needs to approve. Keep it unlocked and try again.")
        }
        let ticket = try await image.sign(request)
        try Task.checkCancellation()
        step = "Installing"
        guard await link.install(files, ticket: ticket) else {
            throw SetupFailure("iOS didn’t confirm the installation. Try again to check.")
        }
    }
}
