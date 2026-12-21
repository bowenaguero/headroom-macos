// SPDX-License-Identifier: MIT
//
// Credentials from the macOS Keychain.
//
// On macOS, Claude Code keeps its login in the login keychain as a generic
// password with the service "Claude Code-credentials"; the value is the same
// JSON it writes to ~/.claude/.credentials.json on Linux. Headroom only reads
// it. The first read shows the system's "Headroom wants to use your
// confidential information" prompt; "Always Allow" stops it coming back.
//
// The claude.ai session key is Headroom's own Keychain item.

import Foundation
import HeadroomCore
import Security

final class KeychainCredentialStore: CredentialStore, @unchecked Sendable {
    static let shared = KeychainCredentialStore()

    static let claudeCodeService = "Claude Code-credentials"
    static let sessionKeyService = "Headroom"
    static let sessionKeyAccount = "claude.ai session key"

    struct KeychainError: LocalizedError {
        var status: OSStatus
        var errorDescription: String? {
            (SecCopyErrorMessageString(status, nil) as String?) ?? "Keychain error \(status)"
        }
    }

    // MARK: Claude Code

    /// Whether to look in the Keychain: only for the default config folder,
    /// since a custom folder means the user pointed Headroom at a file.
    private func usesKeychain(configDir: String) -> Bool {
        configDir.trimmingCharacters(in: .whitespaces).isEmpty &&
            (ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? "").isEmpty
    }

    func hasClaudeCodeLogin(configDir: String) -> Bool {
        if usesKeychain(configDir: configDir) {
            // Asking for attributes only does not show the access prompt.
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: Self.claudeCodeService,
                kSecMatchLimit as String: kSecMatchLimitOne,
                kSecReturnAttributes as String: true,
            ]
            if SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess { return true }
        }
        return FileManager.default.fileExists(atPath: claudeCredentialsFile(configDir: configDir))
    }

    func claudeCodeCredentials(configDir: String) throws -> (json: String, location: String)? {
        if usesKeychain(configDir: configDir) {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: Self.claudeCodeService,
                kSecMatchLimit as String: kSecMatchLimitOne,
                kSecReturnData as String: true,
            ]
            var item: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &item)
            switch status {
            case errSecSuccess:
                if let data = item as? Data, let text = String(data: data, encoding: .utf8) {
                    return (text, "Keychain")
                }
            case errSecItemNotFound:
                break
            default:
                throw KeychainError(status: status)
            }
        }
        let path = claudeCredentialsFile(configDir: configDir)
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        return (String(decoding: data, as: UTF8.self), path)
    }

    // MARK: Session key

    private var sessionKeyQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.sessionKeyService,
            kSecAttrAccount as String: Self.sessionKeyAccount,
        ]
    }

    func sessionKey() throws -> String? {
        var query = sessionKeyQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw KeychainError(status: status) }
        return String(data: data, encoding: .utf8)
    }

    func hasSessionKey() -> Bool {
        var query = sessionKeyQuery
        query[kSecReturnAttributes as String] = true
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    func saveSessionKey(_ key: String) throws {
        let data = Data(key.utf8)
        let update = SecItemUpdate(sessionKeyQuery as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw KeychainError(status: update) }
        var add = sessionKeyQuery
        add[kSecValueData as String] = data
        add[kSecAttrLabel as String] = "Headroom: claude.ai session key"
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    func deleteSessionKey() throws {
        let status = SecItemDelete(sessionKeyQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }
}
