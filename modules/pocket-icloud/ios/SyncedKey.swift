import Foundation
import Security

/// The recorder key in iCloud Keychain, shared with Open Pocket for Mac (TestFlight build) and the
/// person's other devices on the same Apple Account. End-to-end encrypted by iCloud Keychain.
/// Mac: `mac/Sources/OpenPocket/Pocket/SyncedKey.swift` uses the same item.
enum SyncedKey {
  static let service = "com.nestorcodecrafters.openpocket.pocket-key"
  static let account = "session-key"
  static let accessGroup = "G6WL4CPNV3.com.nestorcodecrafters.openpocket"

  private static var query: [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: service,
     kSecAttrAccount as String: account,
     kSecAttrAccessGroup as String: accessGroup,
     kSecAttrSynchronizable as String: true]
  }

  /// Printable ASCII without `&` (it separates the `SK&<key>` login), 8–64 long, like the Mac.
  static func isValid(_ key: String) -> Bool {
    (8...64).contains(key.count) && key.unicodeScalars.allSatisfy { (0x21...0x7E).contains($0.value) && $0 != "&" }
  }

  static func load() -> String? {
    var q = query
    q[kSecReturnData as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitOne
    var out: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data,
          let key = String(data: data, encoding: .utf8), isValid(key) else { return nil }
    return key
  }

  static func save(_ key: String) -> Bool {
    guard isValid(key) else { return false }
    if load() == key { return true }
    let data = Data(key.utf8)
    var status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
    if status == errSecItemNotFound {
      var q = query
      q[kSecValueData as String] = data
      q[kSecAttrLabel as String] = "Open Pocket recorder key"
      q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
      status = SecItemAdd(q as CFDictionary, nil)
    }
    return status == errSecSuccess
  }
}
