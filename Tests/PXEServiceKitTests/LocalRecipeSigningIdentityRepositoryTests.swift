import CryptoKit
import Foundation
import LocalAuthentication
import PXECore
import Security
import Testing
@testable import PXEServiceKit

@Suite("Local recipe signing through an isolated Security adapter")
struct LocalRecipeSigningIdentityRepositoryTests {
    @Test("construction never reads Keychain or creates a private key")
    func sideEffectFreeConstruction() throws {
        let fixture = try LocalRecipeKeychainFixture()
        #expect(fixture.access.queries.isEmpty)
        #expect(fixture.access.additions.isEmpty)
        #expect(fixture.supplier.calls == 0)
    }

    @Test("explicit creation uses one fixed namespace and keeps private bytes out of public metadata")
    func explicitCreationPolicy() throws {
        let fixture = try LocalRecipeKeychainFixture()
        let identity = try fixture.repository.createIdentity(named: "My local recipes")
        let item = try #require(fixture.access.items.first)
        #expect(fixture.supplier.calls == 1)
        #expect(fixture.access.privateReads == 0)
        #expect(item[kSecClass as String] as? String == kSecClassGenericPassword as String)
        #expect(item[kSecAttrService as String] as? String == "dev.pxestudio.localrecipe.signing.v1")
        #expect(item[kSecAttrAccount as String] as? String == identity.id.uuidString.lowercased())
        #expect(item[kSecAttrSynchronizable as String] as? Bool == false)
        #expect(item[kSecUseDataProtectionKeychain as String] as? Bool == true)
        #expect(item[kSecAttrAccessGroup as String] == nil)
        #expect(item[kSecAttrAccessible as String] as? String == kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
        #expect(item[kSecValueData as String] as? Data == LocalRecipeKeychainFixture.privateBytes)
        let metadata = try #require(item[kSecAttrGeneric as String] as? Data)
        #expect(metadata.count <= 4_096)
        #expect(try JSONDecoder().decode(LocalRecipeSigningIdentity.self, from: metadata) == identity)
        let publicFields = try #require(JSONSerialization.jsonObject(with: metadata) as? [String: Any])
        #expect(publicFields["privateKey"] == nil)
        #expect(publicFields["privateBytes"] == nil)
        #expect(publicFields[kSecValueData as String] == nil)
    }

    @Test("listing and explicit selection ask only for bounded public attributes")
    func metadataOnlyListingAndSelection() throws {
        let fixture = try LocalRecipeKeychainFixture()
        try fixture.access.seed(fixture.identity)
        let listing = try fixture.repository.listIdentities()
        let selected = try fixture.repository.selectIdentity(id: fixture.identity.id, expectedRevision: fixture.identity.revision)
        #expect(listing == [fixture.identity])
        #expect(selected == fixture.identity)
        #expect(fixture.access.privateReads == 0)
        #expect(fixture.supplier.calls == 0)
        let queries = fixture.access.queries
        #expect(queries.count == 2)
        #expect(queries[0][kSecMatchLimit as String] as? Int == 17)
        #expect(queries[0][kSecAttrAccount as String] == nil)
        for query in queries {
            #expect(query[kSecReturnAttributes as String] as? Bool == true)
            #expect(query[kSecReturnData as String] as? Bool == false)
            #expect(query[kSecAttrService as String] as? String == KeychainLocalRecipeSigningIdentityRepository.service)
            #expect(query[kSecAttrAccessGroup as String] == nil)
        }
        let contexts = try queries.map { try #require($0[kSecUseAuthenticationContext as String] as? LAContext) }
        #expect(contexts.allSatisfy { $0.interactionNotAllowed })
        #expect(Set(contexts.map(ObjectIdentifier.init)).count == contexts.count)
    }

    @Test("selection rejects a stale revision without reading any secret")
    func staleSelection() throws {
        let fixture = try LocalRecipeKeychainFixture()
        try fixture.access.seed(fixture.identity)
        #expect(throws: LocalRecipeSigningError.identityChanged) {
            try fixture.repository.selectIdentity(id: fixture.identity.id, expectedRevision: UUID())
        }
        #expect(fixture.access.privateReads == 0)
    }

    @Test("a selected identity signs only the canonical local manifest and rechecks the private item")
    func scopedSignatureAndDoubleCheck() throws {
        let fixture = try LocalRecipeKeychainFixture()
        try fixture.access.seed(fixture.identity)
        let message = try localRecipeSigningFixtureMessage()
        let signature = try fixture.repository.sign(message, using: fixture.identity)
        let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: fixture.identity.publicKey)
        #expect(signature.count == 64)
        #expect(publicKey.isValidSignature(signature, for: message))
        #expect(!publicKey.isValidSignature(signature, for: message + Data([0])))
        #expect(fixture.access.privateReads == 2)
        #expect(fixture.supplier.calls == 0)
        #expect(fixture.access.additions.isEmpty)
        let expectedMetadata = try localRecipeFixtureMetadata(fixture.identity)
        for query in fixture.access.queries {
            #expect(query[kSecAttrGeneric as String] as? Data == expectedMetadata)
            #expect(query[kSecAttrAccount as String] as? String == fixture.identity.id.uuidString.lowercased())
        }
    }

    @Test("arbitrary, oversized, noncanonical and foreign manifests cannot read a private key", arguments: [
        "arbitrary", "oversized", "noncanonical", "publisher", "scope", "schema"
    ])
    func invalidMessagesBeforePrivateRead(kind: String) throws {
        let fixture = try LocalRecipeKeychainFixture()
        try fixture.access.seed(fixture.identity)
        var message = try localRecipeSigningFixtureMessage()
        switch kind {
        case "arbitrary": message = Data("sign this arbitrary text".utf8)
        case "oversized": message = Data(repeating: 0, count: RecipePackVerifier.maximumManifestBytes + 1)
        case "noncanonical": message.append(10)
        default:
            var manifest = try RecipePackCanonicalizer.decode(message)
            if kind == "publisher" { manifest.publisherID = "org.example.other" }
            if kind == "scope" { manifest.recipes.removeLast() }
            if kind == "schema" { manifest.schemaVersion += 1 }
            message = try RecipePackCanonicalizer.encode(manifest)
        }
        #expect(throws: LocalRecipeSigningError.self) { try fixture.repository.sign(message, using: fixture.identity) }
        #expect(fixture.access.queries.isEmpty)
        #expect(fixture.access.privateReads == 0)
        #expect(fixture.supplier.calls == 0)
    }

    @Test("changed full metadata or a different private key invalidates a prior selection", arguments: [
        "revision", "name", "date", "publicKey", "secret", "shortSecret", "deleted"
    ])
    func staleIdentityBeforeSignature(kind: String) throws {
        let fixture = try LocalRecipeKeychainFixture()
        try fixture.access.seed(fixture.identity)
        try fixture.change(kind)
        let message = try localRecipeSigningFixtureMessage()
        #expect(throws: LocalRecipeSigningError.identityChanged) {
            try fixture.repository.sign(message, using: fixture.identity)
        }
        #expect(fixture.access.privateReads == 1)
        #expect(fixture.access.additions.isEmpty)
    }

    @Test("changes during signing discard the signature instead of returning stale authority", arguments: [
        "revision", "name", "date", "publicKey", "secret", "shortSecret", "deleted"
    ])
    func identityChangedDuringSignature(kind: String) throws {
        let fixture = try LocalRecipeKeychainFixture()
        try fixture.access.seed(fixture.identity)
        let hookResult = LocalRecipeFixtureHookResult()
        fixture.access.beforePrivateCopy = { count in
            if count == 2 { hookResult.record { try fixture.change(kind) } }
        }
        let message = try localRecipeSigningFixtureMessage()
        #expect(throws: LocalRecipeSigningError.identityChanged) {
            try fixture.repository.sign(message, using: fixture.identity)
        }
        try hookResult.requireSuccess()
        #expect(fixture.access.privateReads == 2)
        #expect(fixture.access.additions.isEmpty)
    }

    @Test("Security locks and cancellation are not collapsed into unavailable", arguments: [
        errSecInteractionNotAllowed, errSecAuthFailed, errSecUserCanceled, errSecNotAvailable, errSecMissingEntitlement
    ])
    func securityFailures(status: OSStatus) throws {
        let fixture = try LocalRecipeKeychainFixture()
        try fixture.access.seed(fixture.identity)
        fixture.access.failure = status
        let expected: LocalRecipeSigningError
        switch status {
        case errSecInteractionNotAllowed: expected = .locked
        case errSecUserCanceled: expected = .cancelled
        default: expected = .unavailable
        }
        #expect(throws: expected) { try fixture.repository.listIdentities() }
        #expect(throws: expected) { try fixture.repository.createIdentity(named: "Another local identity") }
        #expect(throws: expected) {
            try fixture.repository.selectIdentity(id: fixture.identity.id, expectedRevision: fixture.identity.revision)
        }
        let message = try localRecipeSigningFixtureMessage()
        #expect(throws: expected) { try fixture.repository.sign(message, using: fixture.identity) }
        #expect(fixture.supplier.calls == 0)
        #expect(fixture.access.items.count == 1)
        #expect(fixture.access.additions.isEmpty)
    }

    @Test("a post-sign Keychain failure does not return an already computed signature")
    func postSignLock() throws {
        let fixture = try LocalRecipeKeychainFixture()
        try fixture.access.seed(fixture.identity)
        fixture.access.beforePrivateCopy = { count in
            if count == 2 { fixture.access.failure = errSecInteractionNotAllowed }
        }
        let message = try localRecipeSigningFixtureMessage()
        #expect(throws: LocalRecipeSigningError.locked) { try fixture.repository.sign(message, using: fixture.identity) }
        #expect(fixture.access.privateReads == 2)
    }

    @Test("denied unprivileged admission causes no Security access or key creation")
    func deniedAdmission() throws {
        let fixture = try LocalRecipeKeychainFixture()
        let repository = KeychainLocalRecipeSigningIdentityRepository(
            access: fixture.access, keySupplier: { fixture.supplier.supply() }, admission: { false }
        )
        #expect(throws: LocalRecipeSigningError.unavailable) { try repository.listIdentities() }
        #expect(throws: LocalRecipeSigningError.unavailable) { try repository.createIdentity(named: "Local identity") }
        #expect(throws: LocalRecipeSigningError.unavailable) {
            try repository.selectIdentity(id: fixture.identity.id, expectedRevision: fixture.identity.revision)
        }
        let message = try localRecipeSigningFixtureMessage()
        #expect(throws: LocalRecipeSigningError.unavailable) { try repository.sign(message, using: fixture.identity) }
        #expect(fixture.access.queries.isEmpty)
        #expect(fixture.access.additions.isEmpty)
        #expect(fixture.supplier.calls == 0)
    }

    @Test("invalid names fail before key creation or listing", arguments: ["", "  ", "Bad\u{0}name", String(repeating: "a", count: 129)])
    func invalidNames(name: String) throws {
        let fixture = try LocalRecipeKeychainFixture()
        #expect(throws: LocalRecipeSigningError.invalidIdentity) { try fixture.repository.createIdentity(named: name) }
        #expect(fixture.access.queries.isEmpty)
        #expect(fixture.supplier.calls == 0)
    }

    @Test("valid identity names retain the exact supplied text")
    func namePreservation() throws {
        let fixture = try LocalRecipeKeychainFixture()
        let name = "  My recipe signatures  "
        let created = try fixture.repository.createIdentity(named: name)
        let selected = try fixture.repository.selectIdentity(id: created.id, expectedRevision: created.revision)
        #expect(created.name == name)
        #expect(selected.name == name)
    }

    @Test("an invalid injected private key cannot create a Keychain item")
    func invalidPrivateKeyCreation() throws {
        let fixture = try LocalRecipeKeychainFixture()
        let repository = KeychainLocalRecipeSigningIdentityRepository(
            access: fixture.access, keySupplier: { Data(repeating: 7, count: 31) }
        )
        #expect(throws: LocalRecipeSigningError.signingFailed) { try repository.createIdentity(named: "Invalid fixture key") }
        #expect(fixture.access.items.isEmpty)
        #expect(fixture.access.additions.isEmpty)
    }

    @Test("full and over-capacity stores reject creation without generating or deleting keys", arguments: [16, 17])
    func boundedCapacity(count: Int) throws {
        let fixture = try LocalRecipeKeychainFixture()
        for index in 0..<count {
            let identity = LocalRecipeSigningIdentity(id: UUID(), revision: UUID(), name: "Fixture \(index)",
                createdAt: fixture.identity.createdAt, publicKey: fixture.identity.publicKey)
            try fixture.access.seed(identity)
        }
        #expect(throws: LocalRecipeSigningError.capacityExceeded) { try fixture.repository.createIdentity(named: "Over capacity") }
        if count == 17 { #expect(throws: LocalRecipeSigningError.capacityExceeded) { try fixture.repository.listIdentities() } }
        #expect(fixture.supplier.calls == 0)
        #expect(fixture.access.items.count == count)
        #expect(fixture.access.additions.isEmpty)
        #expect(fixture.access.queries.allSatisfy { $0[kSecMatchLimit as String] as? Int == 17 })
    }

    @Test("duplicate-add failure never overwrites an existing identity")
    func duplicateAddPreservesStore() throws {
        let fixture = try LocalRecipeKeychainFixture()
        try fixture.access.seed(fixture.identity)
        fixture.access.addFailure = errSecDuplicateItem
        #expect(throws: LocalRecipeSigningError.identityChanged) { try fixture.repository.createIdentity(named: "Rejected candidate") }
        #expect(fixture.access.items.count == 1)
        #expect(fixture.supplier.calls == 1)
        let selected = try fixture.repository.selectIdentity(id: fixture.identity.id, expectedRevision: fixture.identity.revision)
        #expect(selected == fixture.identity)
    }

    @Test("unknown metadata, excessive metadata and mismatched account seals are preserved and rejected", arguments: ["unknown", "oversized", "account"])
    func malformedMetadataPreserved(kind: String) throws {
        let fixture = try LocalRecipeKeychainFixture()
        try fixture.access.seed(fixture.identity)
        if kind == "oversized" { fixture.access.replaceMetadata(id: fixture.identity.id, bytes: Data(repeating: 0, count: 4_097)) }
        if kind == "account" { fixture.access.replaceAccount(id: fixture.identity.id, account: UUID().uuidString.lowercased()) }
        if kind == "unknown" {
            let metadata = try localRecipeFixtureMetadata(fixture.identity)
            var fields = try #require(JSONSerialization.jsonObject(with: metadata) as? [String: Any])
            fields["unknownAuthority"] = "not accepted"
            let bytes = try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys, .withoutEscapingSlashes])
            fixture.access.replaceMetadata(id: fixture.identity.id, bytes: bytes)
        }
        let originalItems = fixture.access.items
        let originalMetadata = originalItems.map { $0[kSecAttrGeneric as String] as? Data }
        let originalAccounts = originalItems.map { $0[kSecAttrAccount as String] as? String }
        #expect(throws: LocalRecipeSigningError.invalidIdentity) { try fixture.repository.listIdentities() }
        #expect(fixture.access.items.count == originalItems.count)
        #expect(fixture.access.items.map { $0[kSecAttrGeneric as String] as? Data } == originalMetadata)
        #expect(fixture.access.items.map { $0[kSecAttrAccount as String] as? String } == originalAccounts)
        #expect(fixture.access.additions.isEmpty)
        #expect(fixture.access.privateReads == 0)
        #expect(fixture.supplier.calls == 0)
    }

    @Test("the repository never searches another service or a caller-selected access group")
    func namespaceIsolation() throws {
        let fixture = try LocalRecipeKeychainFixture()
        try fixture.access.seed(fixture.identity, service: "fixture.unrelated.credentials")
        let listing = try fixture.repository.listIdentities()
        #expect(listing.isEmpty)
        #expect(fixture.access.privateReads == 0)
        #expect(fixture.access.queries.allSatisfy { $0[kSecAttrService as String] as? String == KeychainLocalRecipeSigningIdentityRepository.service })
    }
}

private struct LocalRecipeKeychainFixture: Sendable {
    // Fixed, explicitly synthetic bytes: no generated key and no live Keychain.
    static let privateBytes = Data(repeating: 7, count: 32)
    static let replacementBytes = Data(repeating: 9, count: 32)
    let access: LocalRecipeMemoryKeychain
    let supplier: LocalRecipeFixtureKeySupplier
    let repository: KeychainLocalRecipeSigningIdentityRepository
    let identity: LocalRecipeSigningIdentity

    init() throws {
        let access = LocalRecipeMemoryKeychain(), supplier = LocalRecipeFixtureKeySupplier()
        let publicKey = try Curve25519.Signing.PrivateKey(rawRepresentation: Self.privateBytes).publicKey.rawRepresentation
        identity = .init(id: UUID(), revision: UUID(), name: "Synthetic local recipes",
            createdAt: Date(timeIntervalSince1970: 1_791_000_000), publicKey: publicKey)
        self.access = access; self.supplier = supplier
        repository = .init(access: access, keySupplier: { supplier.supply() })
    }

    func change(_ kind: String) throws {
        switch kind {
        case "secret": access.replacePrivateBytes(id: identity.id, bytes: Self.replacementBytes)
        case "shortSecret": access.replacePrivateBytes(id: identity.id, bytes: Data(repeating: 7, count: 31))
        case "deleted": access.removeFixture(id: identity.id)
        default:
            let alternatePublic = try Curve25519.Signing.PrivateKey(rawRepresentation: Self.replacementBytes).publicKey.rawRepresentation
            let changed = LocalRecipeSigningIdentity(id: identity.id,
                revision: kind == "revision" ? UUID() : identity.revision,
                name: kind == "name" ? "Changed display name" : identity.name,
                createdAt: kind == "date" ? identity.createdAt.addingTimeInterval(1) : identity.createdAt,
                publicKey: kind == "publicKey" ? alternatePublic : identity.publicKey)
            access.replaceMetadata(id: identity.id, bytes: try localRecipeFixtureMetadata(changed))
        }
    }
}

private func localRecipeSigningFixtureMessage() throws -> Data {
    let draft = CustomRecipeDraft(packSlug: "fixture-signing", version: SemanticVersion("1.0.0")!,
        menuTitle: "Synthetic local Linux", family: .ubuntu, firmware: [.uefiX64],
        exactVolumeLabel: "FIXTURE_LOCAL", exactRelease: "24.04",
        kernelPath: try ManagedRelativePath("casper/vmlinuz"), initrdPaths: [try ManagedRelativePath("casper/initrd")],
        isoSourceArgument: .url, releaseNotes: "Isolated signing repository regression fixture.")
    let context = RecipePackVerificationContext(appVersion: RecipePackManifest.builtInCore.minimumAppVersion)
    return try LocalRecipeAuthoringCompiler.prepare(draft, createdAt: Date(timeIntervalSince1970: 1_791_000_000), context: context).canonicalManifest
}

private func localRecipeFixtureMetadata(_ identity: LocalRecipeSigningIdentity) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(identity)
}

private final class LocalRecipeFixtureKeySupplier: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var calls: Int { lock.withLock { count } }
    func supply() -> Data { lock.withLock { count += 1; return LocalRecipeKeychainFixture.privateBytes } }
}

/// Models only the exact queries used here. All secret data is synthetic and
/// copy returns private values only when explicitly requested by the repository.
private final class LocalRecipeMemoryKeychain: LocalRecipeKeychainAccess, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String: [String: Any]] = [:]
    private var recordedQueries: [[String: Any]] = []
    private var recordedAdditions: [[String: Any]] = []
    private var secretReadCount = 0
    private var injectedFailure: OSStatus?
    private var injectedAddFailure: OSStatus?
    private var privateCopyHook: (@Sendable (Int) -> Void)?
    var queries: [[String: Any]] { lock.withLock { recordedQueries } }
    var additions: [[String: Any]] { lock.withLock { recordedAdditions } }
    var items: [[String: Any]] { lock.withLock { stored.keys.sorted().compactMap { stored[$0] } } }
    var privateReads: Int { lock.withLock { secretReadCount } }
    var failure: OSStatus? { get { lock.withLock { injectedFailure } } set { lock.withLock { injectedFailure = newValue } } }
    var addFailure: OSStatus? { get { lock.withLock { injectedAddFailure } } set { lock.withLock { injectedAddFailure = newValue } } }
    var beforePrivateCopy: (@Sendable (Int) -> Void)? { get { lock.withLock { privateCopyHook } } set { lock.withLock { privateCopyHook = newValue } } }

    func seed(_ identity: LocalRecipeSigningIdentity, service: String = KeychainLocalRecipeSigningIdentityRepository.service) throws {
        let metadata = try localRecipeFixtureMetadata(identity)
        lock.withLock {
            stored[identity.id.uuidString.lowercased()] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: identity.id.uuidString.lowercased(),
                kSecAttrSynchronizable as String: false,
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                kSecAttrGeneric as String: metadata,
                kSecValueData as String: LocalRecipeKeychainFixture.privateBytes
            ]
        }
    }

    func replaceMetadata(id: UUID, bytes: Data) { lock.withLock { stored[id.uuidString.lowercased()]?[kSecAttrGeneric as String] = bytes } }
    func replacePrivateBytes(id: UUID, bytes: Data) { lock.withLock { stored[id.uuidString.lowercased()]?[kSecValueData as String] = bytes } }
    func replaceAccount(id: UUID, account: String) { lock.withLock { stored[id.uuidString.lowercased()]?[kSecAttrAccount as String] = account } }
    func removeFixture(id: UUID) { _ = lock.withLock { stored.removeValue(forKey: id.uuidString.lowercased()) } }

    func copy(_ query: [String: Any]) -> (OSStatus, CFTypeRef?) {
        let isPrivate = query[kSecReturnData as String] as? Bool == true
        let (count, hook) = lock.withLock {
            recordedQueries.append(query)
            if isPrivate { secretReadCount += 1 }
            return (secretReadCount, privateCopyHook)
        }
        if isPrivate { hook?(count) }
        return lock.withLock {
            if let injectedFailure { return (injectedFailure, nil) }
            let matchingItems = stored.keys.sorted().compactMap { stored[$0] }.filter { self.matches(query, item: $0) }
            guard !matchingItems.isEmpty else { return (errSecItemNotFound, nil) }
            let output = matchingItems.map { item in
                var attributes = item
                if !isPrivate { attributes.removeValue(forKey: kSecValueData as String) }
                return attributes
            }
            if query[kSecMatchLimit as String] as? String == kSecMatchLimitOne as String {
                return (errSecSuccess, output[0] as CFDictionary)
            }
            let maximum = query[kSecMatchLimit as String] as? Int ?? 1
            return (errSecSuccess, Array(output.prefix(maximum)) as CFArray)
        }
    }

    func add(_ attributes: [String: Any]) -> OSStatus {
        lock.withLock {
            recordedAdditions.append(attributes)
            if let injectedAddFailure { return injectedAddFailure }
            if let injectedFailure { return injectedFailure }
            guard let account = attributes[kSecAttrAccount as String] as? String else { return errSecParam }
            guard stored[account] == nil else { return errSecDuplicateItem }
            stored[account] = attributes
            return errSecSuccess
        }
    }

    private func matches(_ query: [String: Any], item: [String: Any]) -> Bool {
        for key in [kSecClass, kSecAttrService, kSecAttrAccount] {
            if let expected = query[key as String] as? String, item[key as String] as? String != expected { return false }
        }
        if let expected = query[kSecAttrGeneric as String] as? Data, item[kSecAttrGeneric as String] as? Data != expected { return false }
        if let expected = query[kSecAttrSynchronizable as String] as? Bool, item[kSecAttrSynchronizable as String] as? Bool != expected { return false }
        return true
    }
}

private final class LocalRecipeFixtureHookResult: @unchecked Sendable {
    private let lock = NSLock()
    private var outcome: Result<Void, Error>?
    func record(_ operation: () throws -> Void) {
        let result = Result { try operation() }
        lock.withLock { outcome = result }
    }
    func requireSuccess() throws {
        guard let outcome = lock.withLock({ outcome }) else { throw LocalRecipeSigningError.unavailable }
        try outcome.get()
    }
}
