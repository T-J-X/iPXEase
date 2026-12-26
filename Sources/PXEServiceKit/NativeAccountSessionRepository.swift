import Foundation
import LocalAuthentication
import PXECore
import Security

/// Synchronous atomic admission/replace/clear operations. One repository instance
/// is shared by the app-owned client. No async write may revive a cleared session.
public protocol NativeAccountSessionRepository: Sendable {
    func load() throws -> NativeAccountSession?
    func replace(expectedRevision: UUID?, with session: NativeAccountSession) throws
    func clear(expectedRevision: UUID?) throws
}

/// Synchronous Security boundary, injected by tests without accessing Keychain.
protocol NativeAccountKeychainAccess: Sendable {
    func copy(_ query: [String: Any]) -> (OSStatus, CFTypeRef?)
    func add(_ attributes: [String: Any]) -> OSStatus
    func update(_ query: [String: Any], _ attributes: [String: Any]) -> OSStatus
    func delete(_ query: [String: Any]) -> OSStatus
}
private struct SystemNativeAccountKeychainAccess: NativeAccountKeychainAccess {
    func copy(_ query: [String: Any]) -> (OSStatus, CFTypeRef?) {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return (status, result)
    }
    func add(_ attributes: [String: Any]) -> OSStatus { SecItemAdd(attributes as CFDictionary, nil) }
    func update(_ query: [String: Any], _ attributes: [String: Any]) -> OSStatus {
        SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    }
    func delete(_ query: [String: Any]) -> OSStatus { SecItemDelete(query as CFDictionary) }
}

/// New account storage is deliberately injected and unavailable by default.
/// The reviewed configuration supplies the exact namespace/access-group; no
/// migration or reuse of TLS, helper, unattended-install or old app secrets.
public final class NativeAccountKeychainSessionRepository: NativeAccountSessionRepository, @unchecked Sendable {
    private let configuration: NativeAccountConfiguration
    private let access: any NativeAccountKeychainAccess
    private let lock = NSLock()
    private static let maximumBytes = 65_536

    public init(configuration: NativeAccountConfiguration) {
        self.configuration = configuration; access = SystemNativeAccountKeychainAccess()
    }
    init(configuration: NativeAccountConfiguration, access: any NativeAccountKeychainAccess) {
        self.configuration = configuration; self.access = access
    }

    public func load() throws -> NativeAccountSession? {
        try lock.withLock { try read() }
    }
    public func replace(expectedRevision: UUID?, with session: NativeAccountSession) throws {
        try session.validate(configuration: configuration)
        try lock.withLock {
            let current = try read()
            guard current?.revision == expectedRevision else { throw NativeAccountError.superseded }
            let bytes = try JSONEncoder().encode(session)
            guard bytes.count <= Self.maximumBytes else { throw NativeAccountError.storageUnavailable }
            if current == nil {
                var attributes = query()
                attributes[kSecValueData as String] = bytes
                attributes[kSecAttrGeneric as String] = revisionData(session.revision)
                attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
                let status = access.add(attributes)
                if status == errSecDuplicateItem { throw NativeAccountError.superseded }
                guard status == errSecSuccess else { throw NativeAccountError.storageUnavailable }
            } else {
                var expected = query(); expected[kSecAttrGeneric as String] = revisionData(current!.revision)
                let attributes = [kSecValueData as String: bytes, kSecAttrGeneric as String: revisionData(session.revision)]
                let status = access.update(expected, attributes)
                if status == errSecItemNotFound { throw NativeAccountError.superseded }
                guard status == errSecSuccess else { throw NativeAccountError.storageUnavailable }
            }
        }
    }
    public func clear(expectedRevision: UUID?) throws {
        try lock.withLock {
            let current = try read()
            guard current?.revision == expectedRevision else { throw NativeAccountError.superseded }
            guard current != nil else { return }
            var expected = query(); expected[kSecAttrGeneric as String] = revisionData(current!.revision)
            let status = access.delete(expected)
            if status == errSecItemNotFound { throw NativeAccountError.superseded }
            guard status == errSecSuccess else { throw NativeAccountError.storageUnavailable }
        }
    }

    private func query() -> [String: Any] {
        // A fresh context belongs to this synchronous Security call only. Never
        // reuse an authenticated context or allow an account query to prompt.
        let authentication = LAContext()
        authentication.interactionNotAllowed = true
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: configuration.credentialService,
            kSecAttrAccount as String: configuration.credentialAccount,
            kSecAttrSynchronizable as String: false,
            kSecUseDataProtectionKeychain as String: true,
            kSecUseAuthenticationContext as String: authentication
        ]
        if let group = configuration.credentialAccessGroup { query[kSecAttrAccessGroup as String] = group }
        return query
    }
    private func read() throws -> NativeAccountSession? {
        var query = query(); query[kSecReturnData as String] = true; query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        let (status, result) = access.copy(query)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let item = result as? [String: Any],
              let bytes = item[kSecValueData as String] as? Data,
              let revision = item[kSecAttrGeneric as String] as? Data,
              !bytes.isEmpty, bytes.count <= Self.maximumBytes else { throw NativeAccountError.storageUnavailable }
        do {
            let session = try JSONDecoder().decode(NativeAccountSession.self, from: bytes)
            try session.validate(configuration: configuration)
            guard revision == revisionData(session.revision) else { throw NativeAccountError.storageUnavailable }
            return session
        } catch { throw NativeAccountError.storageUnavailable }
    }
    private func revisionData(_ revision: UUID) -> Data { Data(revision.uuidString.lowercased().utf8) }
}
