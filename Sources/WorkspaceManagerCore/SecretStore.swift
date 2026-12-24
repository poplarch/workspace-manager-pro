import Foundation
import Security

public protocol GeminiSecretStoring: AnyObject {
    func read() -> String?
    func write(_ secret: String) -> Bool
    func delete() -> Bool
}

public final class KeychainGeminiSecretStore: GeminiSecretStoring {
    public static let service = "com.yangfan.workspacemanager.pro"
    public static let account = "gemini_api_key"
    public static let grokAccount = "grok_api_key"
    public static let grokOAuthAccount = "grok_oauth_session"
    public static let bundleAccount = "app_secrets"

    private let accountName: String

    public init(account: String = KeychainGeminiSecretStore.account) {
        self.accountName = account
    }

    public func read() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: accountName,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }

    public func write(_ secret: String) -> Bool {
        let data = Data(secret.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: accountName
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let updated = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updated == errSecSuccess { return true }
        guard updated == errSecItemNotFound else { return false }
        var added = query
        added[kSecValueData as String] = data
        added[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(added as CFDictionary, nil) == errSecSuccess
    }

    public func delete() -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: accountName
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

public enum SecretStore {
    /// Uses the keychain value when present. Otherwise decrypts the AES files, copies the value into the keychain, and always leaves both files in place.
    public static func loadGeminiAPIKey(
        storageDir: URL,
        keychain: GeminiSecretStoring,
        loadFromFiles: (() -> String)? = nil
    ) -> String {
        if let stored = keychain.read(), !stored.isEmpty {
            return stored
        }
        let plain = (loadFromFiles ?? { KeychainHelper.loadAPIKey(storageDir: storageDir) })()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !plain.isEmpty else { return "" }
        guard keychain.write(plain) else { return plain }
        return plain
    }

    /// Deletes only `.api_key.enc` and `.api_key.key` after the keychain value matches the decrypted files. A mismatch leaves both files.
    @discardableResult
    public static func retireGeminiKeyFiles(
        storageDir: URL,
        keychain: GeminiSecretStoring,
        alreadyRead: String? = nil
    ) -> Bool {
        let names = [".api_key.enc", ".api_key.key"]
        let urls = names.map { storageDir.appendingPathComponent($0) }
        guard urls.contains(where: { FileManager.default.fileExists(atPath: $0.path) }) else { return false }
        let stored = (alreadyRead ?? keychain.read() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stored.isEmpty else { return false }
        let plain = KeychainHelper.loadAPIKey(storageDir: storageDir).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !plain.isEmpty, plain == stored else { return false }
        for name in names {
            let url = storageDir.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            do {
                try FileManager.default.removeItem(at: url)
            } catch {
                return false
            }
        }
        return true
    }

    /// Writes the encrypted files first. A keychain failure does not remove them.
    @discardableResult
    public static func saveGeminiAPIKey(
        _ key: String,
        storageDir: URL,
        keychain: GeminiSecretStoring
    ) -> Bool {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty {
            guard keychain.delete() else { return false }
            return KeychainHelper.deleteAPIKey(storageDir: storageDir)
        }
        guard KeychainHelper.saveAPIKey(clean, storageDir: storageDir) else { return false }
        guard keychain.write(clean) else { return true }
        _ = retireGeminiKeyFiles(storageDir: storageDir, keychain: keychain, alreadyRead: clean)
        return true
    }

    public static func loadGrokAPIKey(keychain: GeminiSecretStoring) -> String {
        keychain.read() ?? ""
    }

    @discardableResult
    public static func saveGrokAPIKey(_ key: String, keychain: GeminiSecretStoring) -> Bool {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { return keychain.delete() }
        return keychain.write(clean)
    }

    public static func loadGrokOAuthSession(keychain: GeminiSecretStoring) -> GrokOAuthSession? {
        guard let raw = keychain.read() else { return nil }
        return GrokOAuthSession.decode(raw)
    }

    @discardableResult
    public static func saveGrokOAuthSession(_ session: GrokOAuthSession?, keychain: GeminiSecretStoring) -> Bool {
        guard let session else { return keychain.delete() }
        return keychain.write(session.encoded())
    }

    /// One keychain read when the bundle already exists. Older separate items are read only for the first migration.
    public static func loadLaunchSecrets(
        bundle: GeminiSecretStoring,
        gemini: GeminiSecretStoring,
        grokKey: GeminiSecretStoring,
        oauth: GeminiSecretStoring
    ) -> AppSecrets {
        if let stored = AppSecrets.decode(bundle.read() ?? "") {
            return stored
        }
        let migrated = AppSecrets(
            geminiAPIKey: gemini.read() ?? "",
            grokAPIKey: grokKey.read() ?? "",
            grokOAuth: GrokOAuthSession.decode(oauth.read() ?? "")
        )
        if !migrated.isEmpty {
            _ = bundle.write(migrated.encoded())
        }
        return migrated
    }

    @discardableResult
    public static func saveAppSecrets(_ secrets: AppSecrets, keychain: GeminiSecretStoring) -> Bool {
        if secrets.isEmpty { return keychain.delete() }
        return keychain.write(secrets.encoded())
    }
}
