import Foundation
import Security

/// A service the dock will talk to, and only when a widget for it is on the active profile.
enum DockService: String, Codable, CaseIterable, Identifiable {
    case github, linear, shopify, resend, dub, polar, plausible, datafast

    var id: String { rawValue }

    var title: String {
        switch self {
        case .github: return "GitHub"
        case .linear: return "Linear"
        case .shopify: return "Shopify"
        case .resend: return "Resend"
        case .dub: return "Dub"
        case .polar: return "Polar"
        case .plausible: return "Plausible"
        case .datafast: return "DataFast"
        }
    }

    var tokenLabel: String {
        switch self {
        case .github: return "Personal access token"
        case .shopify: return "Admin access token"
        case .polar: return "Access token"
        default: return "API key"
        }
    }

    var needsShopDomain: Bool { self == .shopify }
    var needsSiteID: Bool { self == .plausible }
}

struct DockCredential: Codable, Equatable {
    var token: String
    var shopDomain: String?
    var siteID: String?
}

/// Tokens live in the Keychain. The profile file never sees them.
///
/// `storage` is injectable so tests can prove a missing token without touching the login keychain.
final class DockAccountStore: ObservableObject {
    @Published private(set) var saved: Set<DockService> = []
    private let serviceName = "ai.psylief.sarvkrit.dock"
    private let memory: Memory?

    /// In-memory stand-in used by tests. The real store has `memory == nil` and talks to Security.
    final class Memory {
        var credentials: [DockService: DockCredential] = [:]
    }

    init(memory: Memory? = nil) {
        self.memory = memory
        if memory == nil { refresh() }
    }

    func hasToken(for service: DockService) -> Bool {
        credential(for: service)?.token.isEmpty == false
    }

    func credential(for service: DockService) -> DockCredential? {
        if memory != nil { return memory?.credentials[service] }
        return Self.read(account: service.rawValue, serviceName: serviceName)
    }

    func save(_ credential: DockCredential, for service: DockService) {
        if memory != nil {
            memory?.credentials[service] = credential
        } else {
            Self.write(credential, account: service.rawValue, serviceName: serviceName)
        }
        saved.insert(service)
    }

    func remove(_ service: DockService) {
        if memory != nil {
            memory?.credentials.removeValue(forKey: service)
        } else {
            Self.delete(account: service.rawValue, serviceName: serviceName)
        }
        saved.remove(service)
    }

    private func refresh() {
        saved = Set(DockService.allCases.filter { hasToken(for: $0) })
    }

    private static func write(_ credential: DockCredential, account: String, serviceName: String) {
        guard let data = try? JSONEncoder().encode(credential) else { return }
        delete(account: account, serviceName: serviceName)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    private static func read(account: String, serviceName: String) -> DockCredential? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let credential = try? JSONDecoder().decode(DockCredential.self, from: data)
        else { return nil }
        return credential
    }

    private static func delete(account: String, serviceName: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
