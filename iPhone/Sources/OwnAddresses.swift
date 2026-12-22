import Darwin
import Foundation

/// This iPhone's own network addresses.
enum OwnAddresses {
    /// Setup needs Wi-Fi: Settings only finds something to pair with there, and iOS opens its controls there.
    static var onWiFi: Bool { all().contains { $0.interface == "en0" && $0.address.count == 4 } }

    /// Whether both ends of a connection are this iPhone. Others on the network can see Morse while it pairs.
    static func bothEnds(of connection: Int32) -> Bool {
        let own = Set(all().map(\.address))
        return [getpeername, getsockname].allSatisfy { name in
            var storage = sockaddr_storage()
            var size = socklen_t(MemoryLayout<sockaddr_storage>.size)
            return withUnsafeMutablePointer(to: &storage) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    name(connection, $0, &size) == 0 && bytes($0).map(own.contains) == true
                }
            }
        }
    }

    private static func all() -> [(interface: String, address: Data)] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(first) }
        return sequence(first: first, next: { $0.pointee.ifa_next }).compactMap { item in
            guard item.pointee.ifa_flags & UInt32(IFF_UP) != 0, let address = item.pointee.ifa_addr.flatMap(bytes)
            else { return nil }
            return (String(cString: item.pointee.ifa_name), address)
        }
    }

    private static func bytes(_ address: UnsafeMutablePointer<sockaddr>) -> Data? {
        let raw = UnsafeRawPointer(address)
        switch Int32(address.pointee.sa_family) {
        case AF_INET:
            return withUnsafeBytes(of: raw.loadUnaligned(as: sockaddr_in.self).sin_addr) { Data($0) }
        case AF_INET6:
            var ip = withUnsafeBytes(of: raw.loadUnaligned(as: sockaddr_in6.self).sin6_addr) { [UInt8]($0) }
            // An IPv4 address inside an IPv6 one.
            if ip.prefix(12) == [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff] { return Data(ip.suffix(4)) }
            // Link-local addresses can carry the interface's number here.
            if ip[0] == 0xfe, ip[1] & 0xc0 == 0x80 { (ip[2], ip[3]) = (0, 0) }
            return Data(ip)
        default: return nil
        }
    }
}
