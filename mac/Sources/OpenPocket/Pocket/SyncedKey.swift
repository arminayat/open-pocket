import Foundation
import Security

/// The Pocket key in iCloud Keychain, shared with Open Pocket on iPhone and on your other Macs
/// (same Apple Account). End-to-end encrypted by iCloud Keychain. Only builds signed with the shared
/// App ID (TestFlight) can use it; the others get `errSecMissingEntitlement` and keep the key on this
/// Mac only. iPhone: `modules/pocket-icloud/ios/SyncedKey.swift` uses the same item.
enum SyncedKey {
    static let service = "com.nestorcodecrafters.openpocket.pocket-key"
    static let account = "session-key"
    static let accessGroup = "G6WL4CPNV3.com.nestorcodecrafters.openpocket"

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account,
         kSecAttrAccessGroup as String: accessGroup,
         kSecAttrSynchronizable as String: true,
         kSecUseDataProtectionKeychain as String: true]
    }

    static func load() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status != errSecSuccess && status != errSecItemNotFound {
            log.info("iCloud Keychain read: \(status, privacy: .public)")
        }
        guard status == errSecSuccess, let data = out as? Data,
              let key = String(data: data, encoding: .utf8), Keystore.isValid(key) else { return nil }
        return key
    }

    /// Saves a key the Pocket accepted. Returns false when this build can't use iCloud Keychain.
    @discardableResult
    static func save(_ key: String) -> Bool {
        guard Keystore.isValid(key) else { return false }
        let data = Data(key.utf8)
        var status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var q = query
            q[kSecValueData as String] = data
            q[kSecAttrLabel as String] = "Open Pocket recorder key"
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            status = SecItemAdd(q as CFDictionary, nil)
        }
        if status != errSecSuccess { log.info("iCloud Keychain write: \(status, privacy: .public)") }
        return status == errSecSuccess
    }
}
