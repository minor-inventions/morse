import NetworkExtension

/// The local VPN. It only connects this iPhone to itself, and turns itself off if Morse doesn't.
final class PacketTunnelProvider: NEPacketTunnelProvider {
    private static let lifetime: TimeInterval = 240
    // iOS can start the next session in this process, so the last one's limit mustn't end it.
    private var limit: DispatchWorkItem?

    override func startTunnel(
        options: [String: NSObject]?, completionHandler: @escaping @Sendable (Error?) -> Void
    ) {
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: LoopRoute.itself)
        let ipv4 = NEIPv4Settings(addresses: [LoopRoute.phone], subnetMasks: ["255.255.255.255"])
        ipv4.includedRoutes = [NEIPv4Route(destinationAddress: LoopRoute.itself, subnetMask: "255.255.255.255")]
        settings.ipv4Settings = ipv4
        settings.mtu = 1500
        // Safe from any queue: iOS documents these methods that way and keeps the provider alive.
        nonisolated(unsafe) let tunnel = self
        let limit = DispatchWorkItem { tunnel.cancelTunnelWithError(nil) }
        self.limit = limit
        DispatchQueue.global().asyncAfter(wallDeadline: .now() + Self.lifetime, execute: limit)
        setTunnelNetworkSettings(settings) { error in
            if error == nil { Self.reflect(tunnel.packetFlow) }
            completionHandler(error)
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping @Sendable () -> Void) {
        limit?.cancel()
        completionHandler()
    }

    private static func reflect(_ flow: NEPacketTunnelFlow) {
        nonisolated(unsafe) let flow = flow
        flow.readPackets { packets, _ in
            let back = packets.compactMap(LoopRoute.turnBack)
            if !back.isEmpty {
                flow.writePackets(back, withProtocols: back.map { _ in NSNumber(value: AF_INET) })
            }
            reflect(flow)
        }
    }
}
