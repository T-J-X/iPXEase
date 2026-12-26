import Foundation
import LocalAuthentication
import PXECore
import Security
import Testing
@testable import PXEServiceKit

@Suite("Native account Keychain contract through an injected Security adapter")
struct NativeAccountKeychainRepositoryTests {
    @Test("storage uses only the configured namespace and private non-synchronizing policy")
    func explicitNamespaceAndPrivatePolicy() throws {
        let fixture = try KeychainAccountFixture()
        let session = try fixture.session()
        try fixture.repository.replace(expectedRevision: nil, with: session)
        let attributes = try #require(fixture.access.item)
        #expect(attributes[kSecAttrService as String] as? String == "fixture-only.reviewed.namespace")
        #expect(attributes[kSecAttrAccount as String] as? String == "fixture-config-owner")
        #expect(attributes[kSecAttrSynchronizable as String] as? Bool == false)
        #expect(attributes[kSecUseDataProtectionKeychain as String] as? Bool == true)
        #expect(attributes[kSecAttrAccessible as String] as? String == kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
        let authentication = try #require(attributes[kSecUseAuthenticationContext as String] as? LAContext)
        #expect(authentication.interactionNotAllowed)
        #expect(attributes[kSecUseAuthenticationUI as String] == nil)
        #expect(try fixture.repository.load() == session)
    }

    @Test("each Security operation uses its own noninteractive authentication context")
    func operationScopedAuthenticationContext() throws {
        let fixture = try KeychainAccountFixture()
        let original = try fixture.session(), replacement = try fixture.session(token: "replacement")
        try fixture.repository.replace(expectedRevision: nil, with: original)
        _ = try fixture.repository.load()
        try fixture.repository.replace(expectedRevision: original.revision, with: replacement)
        try fixture.repository.clear(expectedRevision: replacement.revision)
        let contexts = fixture.access.authenticationContexts
        #expect(contexts.count == 7)
        let allNoninteractive = contexts.allSatisfy { $0.interactionNotAllowed }
        #expect(allNoninteractive)
        #expect(Set(contexts.map(ObjectIdentifier.init)).count == contexts.count)
    }

    @Test("stale expected revision never overwrites or deletes newer credentials")
    func staleRevisionRejected() throws {
        let fixture = try KeychainAccountFixture()
        let old = try fixture.session(), new = try fixture.session(token: "new-access")
        try fixture.repository.replace(expectedRevision: nil, with: old)
        try fixture.repository.replace(expectedRevision: old.revision, with: new)
        #expect(throws: NativeAccountError.superseded) { try fixture.repository.replace(expectedRevision: old.revision, with: old) }
        #expect(throws: NativeAccountError.superseded) { try fixture.repository.clear(expectedRevision: old.revision) }
        #expect(try fixture.repository.load() == new)
    }

    @Test("atomic revision attribute protects replacement across two repository instances")
    func concurrentReplacementFence() throws {
        let fixture = try KeychainAccountFixture()
        let first = try fixture.session(), successor = try fixture.session(token: "owned-successor"), stale = try fixture.session(token: "stale-candidate")
        try fixture.repository.replace(expectedRevision: nil, with: first)
        let peer = NativeAccountKeychainSessionRepository(configuration: fixture.configuration, access: fixture.access)
        let result = KeychainAccountHookResult()
        fixture.access.beforeUpdate = { result.record { try peer.replace(expectedRevision: first.revision, with: successor) } }
        #expect(throws: NativeAccountError.superseded) { try fixture.repository.replace(expectedRevision: first.revision, with: stale) }
        try result.requireSuccess()
        #expect(try fixture.repository.load() == successor)
    }

    @Test("atomic revision attribute protects cleanup when another instance rotates")
    func concurrentDeleteFence() throws {
        let fixture = try KeychainAccountFixture()
        let first = try fixture.session(), successor = try fixture.session(token: "owned-successor")
        try fixture.repository.replace(expectedRevision: nil, with: first)
        let peer = NativeAccountKeychainSessionRepository(configuration: fixture.configuration, access: fixture.access)
        let result = KeychainAccountHookResult()
        fixture.access.beforeDelete = { result.record { try peer.replace(expectedRevision: first.revision, with: successor) } }
        #expect(throws: NativeAccountError.superseded) { try fixture.repository.clear(expectedRevision: first.revision) }
        try result.requireSuccess()
        #expect(try fixture.repository.load() == successor)
    }

    @Test("missing revision seal and another configuration fail without rewriting unknown data")
    func unknownStoredDataPreserved() throws {
        let fixture = try KeychainAccountFixture()
        try fixture.repository.replace(expectedRevision: nil, with: fixture.session())
        fixture.access.removeRevisionAttribute()
        let original = fixture.access.data
        #expect(throws: NativeAccountError.storageUnavailable) { try fixture.repository.load() }
        #expect(throws: NativeAccountError.storageUnavailable) { try fixture.repository.clear(expectedRevision: nil) }
        #expect(fixture.access.data == original)
        let scoped = try KeychainAccountFixture()
        try scoped.repository.replace(expectedRevision: nil, with: scoped.session())
        let scopedOriginal = scoped.access.data
        let changed = try KeychainAccountFixture.configuration(environment: "another-environment")
        let peer = NativeAccountKeychainSessionRepository(configuration: changed, access: scoped.access)
        #expect(throws: NativeAccountError.storageUnavailable) { try peer.load() }
        #expect(scoped.access.data == scopedOriginal)
    }

    @Test("locked or rejected Security writes cannot silently replace credentials")
    func securityFailurePreservesExistingData() throws {
        let fixture = try KeychainAccountFixture()
        let original = try fixture.session()
        try fixture.repository.replace(expectedRevision: nil, with: original)
        fixture.access.failure = errSecInteractionNotAllowed
        #expect(throws: NativeAccountError.storageUnavailable) { try fixture.repository.load() }
        #expect(throws: NativeAccountError.storageUnavailable) {
            try fixture.repository.replace(expectedRevision: original.revision, with: fixture.session(token: "candidate"))
        }
        fixture.access.failure = nil
        #expect(try fixture.repository.load() == original)
    }
}

private struct KeychainAccountFixture {
    let configuration: NativeAccountConfiguration
    let access: KeychainAccountMemoryAccess
    let repository: NativeAccountKeychainSessionRepository
    init() throws {
        let configuration = try Self.configuration(), access = KeychainAccountMemoryAccess()
        self.configuration = configuration; self.access = access
        repository = NativeAccountKeychainSessionRepository(configuration: configuration, access: access)
    }
    func session(token: String = "fixture-access") throws -> NativeAccountSession {
        try .init(configuration: configuration, accessToken: token, refreshToken: "fixture-refresh",
            scopes: configuration.scopes, receivedAt: Date(timeIntervalSince1970: 1_790_812_800), expiresIn: 300)
    }
    static func configuration(environment: String = "fixture-sandbox") throws -> NativeAccountConfiguration {
        try .init(origin: URL(string: "https://accounts.example.test")!, issuer: URL(string: "https://accounts.example.test")!,
            resource: URL(string: "https://accounts.example.test/api/native/v1")!, authorizationEndpoint: URL(string: "https://accounts.example.test/authorize")!,
            tokenEndpoint: URL(string: "https://accounts.example.test/token")!, revocationEndpoint: nil,
            redirectURI: URL(string: "https://callback.example.test/native")!, clientID: "fixture-public-client", environmentID: environment,
            scopes: ["licence:read", "offline_access"], maximumAccessLifetime: 3_600, maximumRefreshLifetime: 86_400,
            authorizationLifetime: 300, requestTimeout: 10, credentialService: "fixture-only.reviewed.namespace", credentialAccount: "fixture-config-owner")
    }
}

/// Emulates atomic SecItem attribute matching. Never calls a Security function.
private final class KeychainAccountMemoryAccess: NativeAccountKeychainAccess, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String: Any]?
    private var injectedFailure: OSStatus?
    private var updateHook: (@Sendable () -> Void)?
    private var deleteHook: (@Sendable () -> Void)?
    private var contexts: [LAContext] = []
    var authenticationContexts: [LAContext] { lock.withLock { contexts } }
    var item: [String: Any]? { lock.withLock { stored } }
    var data: Data? { lock.withLock { stored?[kSecValueData as String] as? Data } }
    var failure: OSStatus? { get { lock.withLock { injectedFailure } } set { lock.withLock { injectedFailure = newValue } } }
    var beforeUpdate: (@Sendable () -> Void)? { get { lock.withLock { updateHook } } set { lock.withLock { updateHook = newValue } } }
    var beforeDelete: (@Sendable () -> Void)? { get { lock.withLock { deleteHook } } set { lock.withLock { deleteHook = newValue } } }
    func removeRevisionAttribute() { _ = lock.withLock { stored?.removeValue(forKey: kSecAttrGeneric as String) } }
    func copy(_ query: [String: Any]) -> (OSStatus, CFTypeRef?) {
        lock.withLock {
            recordAuthentication(query)
            if let injectedFailure { return (injectedFailure, nil) }
            guard let stored, matches(query, stored) else { return (errSecItemNotFound, nil) }
            return (errSecSuccess, stored as CFDictionary)
        }
    }
    func add(_ attributes: [String: Any]) -> OSStatus {
        lock.withLock {
            recordAuthentication(attributes)
            if let injectedFailure { return injectedFailure }
            guard stored == nil else { return errSecDuplicateItem }
            stored = attributes; return errSecSuccess
        }
    }
    func update(_ query: [String: Any], _ attributes: [String: Any]) -> OSStatus {
        let hook = lock.withLock { let hook = updateHook; updateHook = nil; return hook }
        hook?()
        return lock.withLock {
            recordAuthentication(query)
            if let injectedFailure { return injectedFailure }
            guard let current = stored, matches(query, current) else { return errSecItemNotFound }
            stored = current.merging(attributes) { _, new in new }; return errSecSuccess
        }
    }
    func delete(_ query: [String: Any]) -> OSStatus {
        let hook = lock.withLock { let hook = deleteHook; deleteHook = nil; return hook }
        hook?()
        return lock.withLock {
            recordAuthentication(query)
            if let injectedFailure { return injectedFailure }
            guard let current = stored, matches(query, current) else { return errSecItemNotFound }
            stored = nil; return errSecSuccess
        }
    }
    private func matches(_ query: [String: Any], _ item: [String: Any]) -> Bool {
        for key in [kSecAttrService, kSecAttrAccount, kSecAttrAccessGroup] {
            if let expected = query[key as String] as? String, item[key as String] as? String != expected { return false }
        }
        if let revision = query[kSecAttrGeneric as String] as? Data, item[kSecAttrGeneric as String] as? Data != revision { return false }
        return true
    }
    /// Called while holding the fixture lock; retain each context so identity
    /// comparisons cannot accidentally observe a reused deallocated address.
    private func recordAuthentication(_ query: [String: Any]) {
        if let context = query[kSecUseAuthenticationContext as String] as? LAContext {
            contexts.append(context)
        }
    }
}
private final class KeychainAccountHookResult: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Result<Void, Error>?
    func record(_ operation: () throws -> Void) {
        let result: Result<Void, Error>
        do { try operation(); result = .success(()) } catch { result = .failure(error) }
        lock.withLock { self.result = result }
    }
    func requireSuccess() throws {
        guard let result = lock.withLock({ result }) else { throw NativeAccountError.invalidContract }
        try result.get()
    }
}
