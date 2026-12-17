import Foundation
import Security

/// Your API keys, one per service, kept in the macOS Keychain and nowhere else.
///
/// Never logged, never written to UserDefaults or a file.
enum AIKeychain {
    private static let service = "\(AppIdentity.bundleID).ai-api-key"

    private static func query(_ provider: AIProvider) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: provider.rawValue]
    }

    static func load(for provider: AIProvider) -> String? {
        var item = query(provider)
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func save(_ key: String, for provider: AIProvider) -> Bool {
        let data = Data(key.utf8)
        let update = SecItemUpdate(query(provider) as CFDictionary,
                                   [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return true }
        var item = query(provider)
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func delete(for provider: AIProvider) {
        SecItemDelete(query(provider) as CFDictionary)
    }

    static func hasKey(for provider: AIProvider) -> Bool { !(load(for: provider) ?? "").isEmpty }
}
