import Foundation
import Security

/// The Pocket session key on this Mac. Same Keychain item as the `pocket` CLI (service "heypocket").
/// A key the Pocket accepted is also kept in iCloud Keychain (`SyncedKey`) for the other devices.
enum Keystore {
    static let service = "heypocket"
    static let account = "session-key"

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func load() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data,
              let key = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              isValid(key) else { return nil }
        return key
    }

    @discardableResult
    static func save(_ raw: String) -> Bool {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValid(key) else { return false }
        SecItemDelete(query as CFDictionary)
        var q = query
        q[kSecValueData as String] = Data(key.utf8)
        q[kSecAttrLabel as String] = "HeyPocket session key"
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    /// Open Pocket on iPhone's rule: printable ASCII without `&`, which separates the login command
    /// (`SK&<key>`). 8–64 long so keys made by `pocket pair` still fit.
    static func isValid(_ key: String) -> Bool {
        (8...64).contains(key.count) && key.unicodeScalars.allSatisfy { (0x21...0x7E).contains($0.value) && $0 != "&" }
    }

    /// A new random key for pairing a reset Pocket: 16 capital letters and digits, like pocket-libre's `pair`.
    static func random() -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        var key = ""
        while key.count < 16 {
            var byte: UInt8 = 0
            _ = SecRandomCopyBytes(kSecRandomDefault, 1, &byte)
            if byte < 252 { key.append(alphabet[Int(byte) % alphabet.count]) }   // 252 = 7 × 36, no bias
        }
        return key
    }

    static func masked(_ key: String) -> String {
        guard key.count > 4 else { return "••••" }
        return key.prefix(2) + String(repeating: "•", count: key.count - 4) + key.suffix(2)
    }
}
