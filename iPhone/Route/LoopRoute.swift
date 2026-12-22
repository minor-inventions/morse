import Foundation

/// What the local VPN does with a packet: sends it back to this iPhone, or drops it.
/// Adapted from Mobile Dive (MIT, iPhone/Device/licenses/mobile-dive.txt).
enum LoopRoute {
    static let phone = "10.7.0.2"
    /// Where Morse finds this iPhone's own developer services.
    static let itself = "10.7.0.1"

    /// Only plain TCP between the two addresses above, on the ports iOS gives those services.
    static func turnBack(_ packet: Data) -> Data? {
        var bytes = [UInt8](packet)
        func word(_ index: Int) -> UInt16 { UInt16(bytes[index]) << 8 | UInt16(bytes[index + 1]) }
        guard bytes.count >= 40, bytes[0] == 0x45, Int(word(2)) == bytes.count, word(6) & 0xbfff == 0, bytes[9] == 6,
            Array(bytes[12..<20]) == [10, 7, 0, 2, 10, 7, 0, 1], [word(20), word(22)].allSatisfy(allowed)
        else { return nil }
        // The addresses differ in one byte, and trading places leaves both checksums right.
        bytes.swapAt(15, 19)
        return Data(bytes)
    }

    /// 62078 is the service a Mac uses over USB.
    private static func allowed(_ port: UInt16) -> Bool { port >= 49152 && port != 62078 }
}
