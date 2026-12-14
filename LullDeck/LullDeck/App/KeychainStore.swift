import Foundation
import Security

/// Generic-password Keychain items for LullDeck's secrets: Web API tokens and the Soloist API key.
nonisolated struct KeychainStore: Sendable {
    enum Account: String, Sendable {
        case webAPITokens = "web-api-tokens"
        case soloistAPIKey = "soloist-api-key"
    }

    struct Failure: Error, CustomStringConvertible {
        let operation: String
        let status: OSStatus
        var description: String {
            let message = SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
            return "Keychain \(operation) failed: \(message)"
        }
    }

    let service: String

    /// Under unit tests the app's own items are left alone: each test build is signed
    /// differently, so touching them would stop the test host at a Keychain prompt.
    init(service: String = (Bundle.main.bundleIdentifier ?? "com.jeffpeck.LullDeck")
                           + (AppPaths.isRunningTests ? ".tests" : "")) {
        self.service = service
    }

    func data(for account: Account) throws -> Data? {
        var query = baseQuery(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess: return result as? Data
        case errSecItemNotFound: return nil
        default: throw Failure(operation: "read", status: status)
        }
    }

    func set(_ data: Data, for account: Account) throws {
        let update = [kSecValueData as String: data]
        let status = SecItemUpdate(baseQuery(account) as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var item = baseQuery(account)
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecSuccess else { throw Failure(operation: "add", status: added) }
        } else if status != errSecSuccess {
            throw Failure(operation: "update", status: status)
        }
    }

    func delete(_ account: Account) throws {
        let status = SecItemDelete(baseQuery(account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw Failure(operation: "delete", status: status)
        }
    }

    func string(for account: Account) throws -> String? {
        try data(for: account).map { String(decoding: $0, as: UTF8.self) }
    }

    func set(_ string: String, for account: Account) throws {
        try set(Data(string.utf8), for: account)
    }

    private func baseQuery(_ account: Account) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account.rawValue,
        ]
    }
}
