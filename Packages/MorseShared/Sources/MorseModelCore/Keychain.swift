import Foundation
import Security

/// Where API keys live. The real one is the Keychain; tests use a fake.
public protocol KeyStore: Sendable {
    /// Whether other processes can update the same credentials. Wrappers forward this property.
    var isSharedAcrossProcesses: Bool { get }
    func key(for account: String) -> String?
    /// Whether a key is saved, without reading it.
    func contains(_ account: String) -> Bool
    /// Whether there's certainly none. A store that can't be asked right now doesn't know.
    func isMissing(_ account: String) -> Bool
    /// Saves `key`, or deletes it when nil.
    func setKey(_ key: String?, for account: String) throws
}

extension KeyStore {
    public var isSharedAcrossProcesses: Bool { false }
    public func contains(_ account: String) -> Bool { key(for: account) != nil }
    public func isMissing(_ account: String) -> Bool { !contains(account) }
}

/// API keys as generic passwords in the user's login Keychain, never in a
/// file or preferences. One item per provider, and per server for
/// OpenAI-compatible ones, so a key only ever goes where it was saved for.
public struct Keychain: KeyStore {
    public var isSharedAcrossProcesses: Bool { true }
    public let service: String

    public init(service: String) {
        self.service = service
    }

    public struct Failure: Error, CustomStringConvertible {
        public let status: OSStatus
        public var description: String {
            SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)"
        }
    }

    public func key(for account: String) -> String? {
        var query = base(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    public func contains(_ account: String) -> Bool { find(account) == errSecSuccess }
    public func isMissing(_ account: String) -> Bool { find(account) == errSecItemNotFound }

    /// Asks only whether the item exists, so macOS never prompts for it.
    private func find(_ account: String) -> OSStatus {
        var query = base(account)
        query[kSecReturnAttributes as String] = true
        var item: CFTypeRef?
        return SecItemCopyMatching(query as CFDictionary, &item)
    }

    /// Updates an existing key in place, so a failed save never loses the old one.
    public func setKey(_ key: String?, for account: String) throws {
        guard let key else {
            let deleted = SecItemDelete(base(account) as CFDictionary)
            guard deleted == errSecSuccess || deleted == errSecItemNotFound else { throw Failure(status: deleted) }
            return
        }
        let data = Data(key.utf8)
        let updated = SecItemUpdate(base(account) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if updated == errSecSuccess { return }
        guard updated == errSecItemNotFound else { throw Failure(status: updated) }

        var item = base(account)
        item[kSecValueData as String] = data
        #if os(iOS)
            item[kSecAttrLabel as String] = "Morse ChatGPT"
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        #else
            item[kSecAttrLabel as String] = "Morse cleanup key (\(account))"
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        #endif
        let added = SecItemAdd(item as CFDictionary, nil)
        guard added == errSecSuccess else { throw Failure(status: added) }
    }

    private func base(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
