@preconcurrency import NetworkExtension

/// Turns the local VPN on and off. iOS runs one VPN at a time, so this replaces any other until it's closed.
/// Adapted from Mobile Dive (MIT, iPhone/Device/licenses/mobile-dive.txt).
@MainActor final class LocalRoute {
    private var connection: NEVPNConnection?

    func open() async throws {
        let manager: NETunnelProviderManager
        do {
            manager = try await Self.saved() ?? NETunnelProviderManager()
            let settings = NETunnelProviderProtocol()
            settings.providerBundleIdentifier = Self.provider
            settings.serverAddress = "This iPhone"
            settings.disconnectOnSleep = true
            manager.protocolConfiguration = settings
            manager.localizedDescription = "Morse setup"
            manager.isEnabled = true
            // The first save asks the user to allow it.
            try await manager.saveToPreferences()
            try await manager.loadFromPreferences()
        } catch {
            throw SetupFailure(
                "Morse needs the local VPN to reach this iPhone’s own controls. Try again and allow it.", error)
        }
        let connection = manager.connection
        self.connection = connection
        // One left on by an interrupted setup.
        await close()
        // Closing waits even after Stop, and starting would replace the user's own VPN.
        try Task.checkCancellation()
        do { try connection.startVPNTunnel() } catch { throw Self.failure(error) }
        for round in 0..<80 {
            try await Task.sleep(for: .milliseconds(150))
            if connection.status == .connected { return }
            if round > 8, Self.isOff(connection) { break }
        }
        let reason: (any Error)? = await withCheckedContinuation { done in
            connection.fetchLastDisconnectError { done.resume(returning: $0) }
        }
        throw Self.failure(reason)
    }

    func close() async {
        guard let connection else { return }
        connection.stopVPNTunnel()
        // Even after Stop, wait for the VPN to go.
        await Task {
            for _ in 0..<50 where !Self.isOff(connection) { try? await Task.sleep(for: .milliseconds(100)) }
        }.value
    }

    private static let provider = "\(Bundle.main.bundleIdentifier ?? "").route"

    private static func saved() async throws -> NETunnelProviderManager? {
        try await NETunnelProviderManager.loadAllFromPreferences().first {
            ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == provider
        }
    }

    private static func isOff(_ connection: NEVPNConnection) -> Bool {
        connection.status == .disconnected || connection.status == .invalid
    }

    private static func failure(_ error: (any Error)?) -> SetupFailure {
        SetupFailure("The local VPN didn’t start. Turn off any other VPN in Settings, then try again.", error)
    }
}
