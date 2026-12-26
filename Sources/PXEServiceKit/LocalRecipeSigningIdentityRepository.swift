import CryptoKit
import Darwin
import Foundation
import LocalAuthentication
import PXECore
import Security

/// Explicit operator actions only. Constructing a repository does not access
/// Keychain, create an identity, approve trust or sign anything.
public protocol LocalRecipeSigningIdentityRepository: Sendable {
    func listIdentities() throws -> [LocalRecipeSigningIdentity]
    func createIdentity(named name: String) throws -> LocalRecipeSigningIdentity
    func selectIdentity(id: UUID, expectedRevision: UUID) throws -> LocalRecipeSigningIdentity
    func sign(_ message: Data, using identity: LocalRecipeSigningIdentity) throws -> Data
}

/// Tests inject this boundary and known fixture bytes; they never call Security.
/// There is deliberately no update, delete or caller-supplied namespace route.
protocol LocalRecipeKeychainAccess: Sendable {
    func copy(_ query: [String: Any]) -> (OSStatus, CFTypeRef?)
    func add(_ attributes: [String: Any]) -> OSStatus
}

private struct SystemLocalRecipeKeychainAccess: LocalRecipeKeychainAccess {
    func copy(_ query: [String: Any]) -> (OSStatus, CFTypeRef?) {
        guard geteuid() != 0 else { return (errSecNotAvailable, nil) }
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return (status, result)
    }

    func add(_ attributes: [String: Any]) -> OSStatus {
        guard geteuid() != 0 else { return errSecNotAvailable }
        return SecItemAdd(attributes as CFDictionary, nil)
    }
}

/// The unprivileged app owns local authoring identities. Private Ed25519 bytes
/// remain confined to this repository and a non-synchronizing Keychain item.
/// Public metadata lives in kSecAttrGeneric, separate from the private value.
public final class KeychainLocalRecipeSigningIdentityRepository: LocalRecipeSigningIdentityRepository, @unchecked Sendable {
    static let service = "dev.pxestudio.localrecipe.signing.v1"
    static let maximumIdentities = 16
    static let maximumMetadataBytes = 4_096

    // Serializes app-owned instances. Keychain does not provide a multi-item
    // transaction: this is not a global capacity guarantee across processes.
    // A competing identity is never deleted to repair an over-capacity store.
    private static let operationLock = NSLock()
    private let access: any LocalRecipeKeychainAccess
    private let keySupplier: @Sendable () throws -> Data
    private let admission: @Sendable () -> Bool

    public init() {
        access = SystemLocalRecipeKeychainAccess()
        keySupplier = { Curve25519.Signing.PrivateKey().rawRepresentation }
        admission = { geteuid() != 0 }
    }

    init(
        access: any LocalRecipeKeychainAccess,
        keySupplier: @escaping @Sendable () throws -> Data,
        admission: @escaping @Sendable () -> Bool = { true }
    ) {
        self.access = access
        self.keySupplier = keySupplier
        self.admission = admission
    }

    public func listIdentities() throws -> [LocalRecipeSigningIdentity] {
        try Self.operationLock.withLock {
            try admit()
            return try listMetadata()
        }
    }

    public func createIdentity(named name: String) throws -> LocalRecipeSigningIdentity {
        // Invalid names cannot cause a private-key operation or a Keychain read.
        try LocalRecipeSigningIdentity.validateName(name)
        return try Self.operationLock.withLock {
            try admit()
            guard try listMetadata().count < Self.maximumIdentities else {
                throw LocalRecipeSigningError.capacityExceeded
            }
            var privateBytes: Data
            do { privateBytes = try keySupplier() }
            catch let error as LocalRecipeSigningError { throw error }
            catch { throw LocalRecipeSigningError.signingFailed }
            defer { privateBytes.resetBytes(in: 0..<privateBytes.count) }
            guard privateBytes.count == 32 else { throw LocalRecipeSigningError.signingFailed }
            let privateKey: Curve25519.Signing.PrivateKey
            do { privateKey = try .init(rawRepresentation: privateBytes) }
            catch { throw LocalRecipeSigningError.signingFailed }
            let identity = LocalRecipeSigningIdentity(
                id: UUID(), revision: UUID(), name: name, createdAt: Date(),
                publicKey: privateKey.publicKey.rawRepresentation
            )
            try identity.validate()
            var attributes = query(account: identity.id)
            attributes[kSecAttrGeneric as String] = try encodeMetadata(identity)
            attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            attributes[kSecValueData as String] = privateBytes
            let status = access.add(attributes)
            guard status == errSecSuccess else { throw failure(status) }
            // No implicit trust, selection, preferences, file export or signing.
            return identity
        }
    }

    public func selectIdentity(id: UUID, expectedRevision: UUID) throws -> LocalRecipeSigningIdentity {
        try Self.operationLock.withLock {
            try admit()
            var query = query(account: id)
            query[kSecReturnAttributes as String] = true
            query[kSecReturnData as String] = false
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            let (status, result) = access.copy(query)
            guard status == errSecSuccess else { throw failure(status) }
            guard let item = result as? [String: Any] else { throw LocalRecipeSigningError.invalidIdentity }
            let identity = try decodeMetadata(item, permitsPrivateData: false)
            guard identity.id == id, identity.revision == expectedRevision else {
                throw LocalRecipeSigningError.identityChanged
            }
            return identity
        }
    }

    public func sign(_ message: Data, using identity: LocalRecipeSigningIdentity) throws -> Data {
        try identity.validate()
        // Reject arbitrary data, another publisher and out-of-scope manifests
        // before reading any private value. Trust and publication remain separate.
        try validateSigningMessage(message)
        return try Self.operationLock.withLock {
            try admit()
            let before = try readPrivateKey(matching: identity)
            let signature: Data
            do { signature = try before.signature(for: message) }
            catch { throw LocalRecipeSigningError.signingFailed }
            guard signature.count == 64,
                  before.publicKey.isValidSignature(signature, for: message) else {
                throw LocalRecipeSigningError.signingFailed
            }
            // A changed/deleted item, revision, name, date or key invalidates the
            // result. A signature is never returned from a stale selection.
            let after = try readPrivateKey(matching: identity)
            guard before.rawRepresentation == after.rawRepresentation else {
                throw LocalRecipeSigningError.identityChanged
            }
            return signature
        }
    }

    private func admit() throws {
        guard admission() else { throw LocalRecipeSigningError.unavailable }
    }

    private func query(account: UUID? = nil) -> [String: Any] {
        let authentication = LAContext()
        authentication.interactionNotAllowed = true
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrSynchronizable as String: false,
            kSecUseDataProtectionKeychain as String: true,
            kSecUseAuthenticationContext as String: authentication
        ]
        if let account { query[kSecAttrAccount as String] = account.uuidString.lowercased() }
        return query
    }

    private func listMetadata() throws -> [LocalRecipeSigningIdentity] {
        var query = query()
        query[kSecReturnAttributes as String] = true
        query[kSecReturnData as String] = false
        // A numeric bound avoids an unbounded result and detects a 17th item.
        query[kSecMatchLimit as String] = Self.maximumIdentities + 1
        let (status, result) = access.copy(query)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess else { throw failure(status) }
        guard let items = result as? [[String: Any]] else { throw LocalRecipeSigningError.invalidIdentity }
        guard items.count <= Self.maximumIdentities else { throw LocalRecipeSigningError.capacityExceeded }
        let identities = try items.map { try decodeMetadata($0, permitsPrivateData: false) }
        guard Set(identities.map(\.id)).count == identities.count else {
            throw LocalRecipeSigningError.invalidIdentity
        }
        return identities.sorted {
            $0.createdAt == $1.createdAt
                ? $0.id.uuidString < $1.id.uuidString
                : $0.createdAt < $1.createdAt
        }
    }

    private func encodeMetadata(_ identity: LocalRecipeSigningIdentity) throws -> Data {
        try identity.validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let bytes = try encoder.encode(identity)
        guard !bytes.isEmpty, bytes.count <= Self.maximumMetadataBytes else {
            throw LocalRecipeSigningError.invalidIdentity
        }
        return bytes
    }

    private func decodeMetadata(_ item: [String: Any], permitsPrivateData: Bool) throws -> LocalRecipeSigningIdentity {
        guard item[kSecAttrService as String] as? String == Self.service,
              item[kSecAttrSynchronizable as String] as? Bool == false,
              item[kSecAttrAccessible as String] as? String == kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String,
              permitsPrivateData || item[kSecValueData as String] == nil,
              let bytes = item[kSecAttrGeneric as String] as? Data,
              !bytes.isEmpty, bytes.count <= Self.maximumMetadataBytes else {
            throw LocalRecipeSigningError.invalidIdentity
        }
        do {
            let identity = try JSONDecoder().decode(LocalRecipeSigningIdentity.self, from: bytes)
            try identity.validate()
            guard item[kSecAttrAccount as String] as? String == identity.id.uuidString.lowercased(),
                  try encodeMetadata(identity) == bytes else {
                throw LocalRecipeSigningError.invalidIdentity
            }
            return identity
        } catch { throw LocalRecipeSigningError.invalidIdentity }
    }

    private func readPrivateKey(matching expected: LocalRecipeSigningIdentity) throws -> Curve25519.Signing.PrivateKey {
        var query = query(account: expected.id)
        query[kSecAttrGeneric as String] = try encodeMetadata(expected)
        query[kSecReturnAttributes as String] = true
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        let (status, result) = access.copy(query)
        guard status == errSecSuccess else { throw failure(status) }
        guard let item = result as? [String: Any] else { throw LocalRecipeSigningError.identityChanged }
        let actual: LocalRecipeSigningIdentity
        do { actual = try decodeMetadata(item, permitsPrivateData: true) }
        catch { throw LocalRecipeSigningError.identityChanged }
        guard actual == expected,
              var privateBytes = item[kSecValueData as String] as? Data,
              privateBytes.count == 32 else { throw LocalRecipeSigningError.identityChanged }
        defer { privateBytes.resetBytes(in: 0..<privateBytes.count) }
        do {
            let key = try Curve25519.Signing.PrivateKey(rawRepresentation: privateBytes)
            guard key.publicKey.rawRepresentation == expected.publicKey else {
                throw LocalRecipeSigningError.identityChanged
            }
            return key
        } catch { throw LocalRecipeSigningError.identityChanged }
    }

    private func validateSigningMessage(_ message: Data) throws {
        guard !message.isEmpty, message.count <= RecipePackVerifier.maximumManifestBytes else {
            throw LocalRecipeSigningError.invalidReview("The canonical local recipe manifest is empty or exceeds 1 MiB.")
        }
        do {
            let manifest = try RecipePackCanonicalizer.decode(message)
            guard try RecipePackCanonicalizer.encode(manifest) == message,
                  manifest.schemaVersion == RecipePackManifest.currentSchemaVersion,
                  manifest.publisherID == LocalRecipeSigningIdentity.publisherID else {
                throw LocalRecipeSigningError.invalidReview("The manifest is not canonical or belongs to another publisher.")
            }
            try LocalRecipePackScope.validate(manifest)
        } catch let error as LocalRecipeSigningError { throw error }
        catch { throw LocalRecipeSigningError.invalidReview("Only a canonical manifest from the bounded local recipe editor can be signed.") }
    }

    private func failure(_ status: OSStatus) -> LocalRecipeSigningError {
        switch status {
        case errSecUserCanceled: .cancelled
        case errSecInteractionNotAllowed: .locked
        case errSecItemNotFound, errSecDuplicateItem: .identityChanged
        // Authorization denial, missing entitlement and unavailable Keychain
        // remain unavailable; none is evidence of a locked Keychain or a reset.
        default: .unavailable
        }
    }
}
