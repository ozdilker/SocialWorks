import Foundation
import Security

/// Gizli değerleri (yapay zeka API anahtarları, yerel geliştirme anahtarları) cihazın anahtar zincirinde saklar,
/// UserDefaults'ta değil. Sosyal hesap erişim anahtarları burada değil, sunucuda şifreli durur.
public enum KeychainStore {
    public static let service = "com.ilkerozdemir.socialworks"
    public static let geminiAccount = "gemini-api-key"
    public static let openaiAccount = "openai-api-key"
    /// SocialWorks oturumu (sosyal hesap anahtarı değil).
    public static let sessionAccount = "backend-session"

    public static func load(account: String) -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Boş değer kaydı siler.
    @discardableResult
    public static func save(_ value: String, account: String) -> Bool {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty else { return true }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
}
