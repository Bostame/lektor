import Foundation
import Security

/// Consolidated encrypted secrets stored as a single macOS Keychain entry ("Lektor API Keys")
/// so ad-hoc updates trigger at most one Keychain authorization prompt instead of multiple.
struct LektorSecretBundle: Codable, Equatable {
    var gateway: String = ""
    var direct: String = ""
    var deepl: String = ""
    /// Per-provider API keys keyed by provider ID (`gemini`, `claude`, `openai`, `mistral`, `custom`, `deepl`).
    var providerKeys: [String: String] = [:]

    init(
        gateway: String = "",
        direct: String = "",
        deepl: String = "",
        providerKeys: [String: String] = [:]
    ) {
        self.gateway = gateway
        self.direct = direct
        self.deepl = deepl
        self.providerKeys = providerKeys
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.gateway = try c.decodeIfPresent(String.self, forKey: .gateway) ?? ""
        self.direct = try c.decodeIfPresent(String.self, forKey: .direct) ?? ""
        self.deepl = try c.decodeIfPresent(String.self, forKey: .deepl) ?? ""
        self.providerKeys = try c.decodeIfPresent([String: String].self, forKey: .providerKeys) ?? [:]
    }

    var isEmpty: Bool {
        gateway.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        direct.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        deepl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        providerKeys.values.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

/// Enterprise secret-at-rest storage backed by macOS Keychain (Security.framework).
/// Transparently migrates legacy per-account Keychain items & plaintext UserDefaults keys
/// only after confirming Keychain persistence succeeded.
enum KeychainStore {
    private static let service = "dev.lektor.mac"
    private static let bundleAccount = "lektor_api_keys"
    private static let friendlyLabel = "Lektor API Keys"
    private static let friendlyDescription = "Saved Lektor API keys (never shared outside your chosen AI server)"

    @discardableResult
    static func save(_ value: String, account: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            delete(account: account)
            return true
        }
        guard let data = trimmed.data(using: .utf8) else { return false }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrLabel as String: friendlyLabel,
            kSecAttrDescription as String: friendlyDescription,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]

        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecSuccess {
            return true
        }
        if status == errSecItemNotFound {
            var addQuery = query
            addQuery.merge(attributes) { _, new in new }
            return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
        }
        return false
    }

    static func load(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let str = String(data: data, encoding: .utf8) else {
            return nil
        }
        return str
    }

    static func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// Saves all Lektor API keys into a single labeled Keychain item ("Lektor API Keys").
    @discardableResult
    static func saveBundle(_ bundle: LektorSecretBundle) -> Bool {
        var cleanMap: [String: String] = [:]
        for (k, v) in bundle.providerKeys {
            let trimmedVal = v.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedVal.isEmpty {
                cleanMap[k] = trimmedVal
            }
        }
        let clean = LektorSecretBundle(
            gateway: bundle.gateway.trimmingCharacters(in: .whitespacesAndNewlines),
            direct: bundle.direct.trimmingCharacters(in: .whitespacesAndNewlines),
            deepl: bundle.deepl.trimmingCharacters(in: .whitespacesAndNewlines),
            providerKeys: cleanMap
        )
        if clean.isEmpty {
            delete(account: bundleAccount)
            return true
        }
        guard let data = try? JSONEncoder().encode(clean),
              let json = String(data: data, encoding: .utf8) else {
            return false
        }
        return save(json, account: bundleAccount)
    }

    /// Loads the consolidated bundle, migrating any legacy per-account Keychain items
    /// or plaintext UserDefaults keys safely (purging old entries only after verified save).
    static func loadBundle() -> LektorSecretBundle {
        if let raw = load(account: bundleAccount),
           let data = raw.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(LektorSecretBundle.self, from: data) {
            purgeLegacyUserDefaults()
            return decoded
        }

        let legacyGateway = load(account: "gateway_api_key")
            ?? UserDefaults.standard.string(forKey: "lektor.apiKey") ?? ""
        let legacyDirect = load(account: "direct_api_key")
            ?? UserDefaults.standard.string(forKey: "lektor.directAPIKey") ?? ""
        let legacyDeepL = load(account: "deepl_api_key")
            ?? UserDefaults.standard.string(forKey: "lektor.deeplAPIKey") ?? ""

        let migrated = LektorSecretBundle(
            gateway: legacyGateway.trimmingCharacters(in: .whitespacesAndNewlines),
            direct: legacyDirect.trimmingCharacters(in: .whitespacesAndNewlines),
            deepl: legacyDeepL.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        if !migrated.isEmpty && saveBundle(migrated) {
            delete(account: "gateway_api_key")
            delete(account: "direct_api_key")
            delete(account: "deepl_api_key")
            purgeLegacyUserDefaults()
        }
        return migrated
    }

    private static func purgeLegacyUserDefaults() {
        for key in ["lektor.apiKey", "lektor.directAPIKey", "lektor.deeplAPIKey"] {
            if UserDefaults.standard.object(forKey: key) != nil {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }
}
