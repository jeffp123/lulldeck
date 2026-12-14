import Foundation

/// Where Web API tokens persist between launches. Tests use an in-memory version.
nonisolated protocol TokenStorage: Sendable {
    func load() throws -> WebAPITokens?
    func save(_ tokens: WebAPITokens) throws
    func clear() throws
}

/// Tokens as one JSON item in the Keychain. Never written anywhere else.
nonisolated struct KeychainTokenStorage: TokenStorage {
    let keychain: KeychainStore

    init(keychain: KeychainStore = KeychainStore()) {
        self.keychain = keychain
    }

    func load() throws -> WebAPITokens? {
        guard let data = try keychain.data(for: .webAPITokens) else { return nil }
        return try JSONDecoder().decode(WebAPITokens.self, from: data)
    }

    func save(_ tokens: WebAPITokens) throws {
        try keychain.set(JSONEncoder().encode(tokens), for: .webAPITokens)
    }

    func clear() throws {
        try keychain.delete(.webAPITokens)
    }
}
