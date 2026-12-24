import CryptoKit
import Foundation
import Security

public enum KeychainHelper {
    private static let legacyService = KeychainGeminiSecretStore.service
    private static let legacyAccount = KeychainGeminiSecretStore.account

    public static func defaultStorageDirectory() -> URL {
        defaultStorageDir
    }

    private static var defaultStorageDir: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport.appendingPathComponent("WorkspaceManagerPro", isDirectory: true)
    }

    private static func keyFileURL(in dir: URL) -> URL {
        dir.appendingPathComponent(".api_key.enc")
    }

    private static func masterKeyURL(in dir: URL) -> URL {
        dir.appendingPathComponent(".api_key.key")
    }

    private static func loadOrCreateSymmetricKey(in dir: URL, createIfMissing: Bool) -> SymmetricKey? {
        let keyURL = masterKeyURL(in: dir)
        if let raw = try? Data(contentsOf: keyURL), raw.count == 32 {
            return SymmetricKey(data: raw)
        }
        guard createIfMissing else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let newKey = SymmetricKey(size: .bits256)
        let keyData = newKey.withUnsafeBytes { Data($0) }
        do {
            try keyData.write(to: keyURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: keyURL.path)
            return newKey
        } catch {
            return nil
        }
    }

    public static func saveAPIKey(_ key: String, storageDir: URL? = nil) -> Bool {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            return deleteAPIKey(storageDir: storageDir)
        }
        let dir = storageDir ?? defaultStorageDir
        guard let symKey = loadOrCreateSymmetricKey(in: dir, createIfMissing: true),
              let plainData = clean.data(using: .utf8),
              let sealed = try? AES.GCM.seal(plainData, using: symKey),
              let combined = sealed.combined else {
            return false
        }
        let encURL = keyFileURL(in: dir)
        do {
            try combined.write(to: encURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: encURL.path)
            return true
        } catch {
            return false
        }
    }

    public static func loadAPIKey(storageDir: URL? = nil) -> String {
        let dir = storageDir ?? defaultStorageDir
        let encURL = keyFileURL(in: dir)
        guard let combined = try? Data(contentsOf: encURL),
              let symKey = loadOrCreateSymmetricKey(in: dir, createIfMissing: false),
              let sealedBox = try? AES.GCM.SealedBox(combined: combined),
              let plain = try? AES.GCM.open(sealedBox, using: symKey),
              let str = String(data: plain, encoding: .utf8) else {
            return ""
        }
        return str
    }

    @discardableResult
    public static func deleteAPIKey(storageDir: URL? = nil) -> Bool {
        let dir = storageDir ?? defaultStorageDir
        let encURL = keyFileURL(in: dir)
        if FileManager.default.fileExists(atPath: encURL.path) {
            do {
                try FileManager.default.removeItem(at: encURL)
            } catch {
                return false
            }
        }
        return true
    }

    /// Optional explicit one-time import from legacy macOS Keychain (never called automatically on startup).
    public static func importFromLegacyKeychain() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: legacyService,
            kSecAttrAccount as String: legacyAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data,
              let str = String(data: data, encoding: .utf8) else {
            return ""
        }
        return str
    }
}
