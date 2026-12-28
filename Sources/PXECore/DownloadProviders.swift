import CryptoKit
import Foundation

public enum DownloadProviderError: Error, LocalizedError, Sendable, Equatable {
    case invalidManifest(String)
    case unsupportedSchema(Int)
    case canonicalBytesMismatch
    case incompatibleApplication
    case untrustedKey(String)
    case signatureInvalid
    case artifactNotFound(String)
    case invalidJob(String)

    public var errorDescription: String? {
        switch self {
        case .invalidManifest(let message): message
        case .unsupportedSchema(let version): "Unsupported download-provider schema \(version)."
        case .canonicalBytesMismatch: "The download-provider manifest is not the exact canonical document."
        case .incompatibleApplication: "The download provider is incompatible with this IPXease version."
        case .untrustedKey(let keyID): "The download-provider signing key is not trusted: \(keyID)."
        case .signatureInvalid: "The download-provider signature is invalid."
        case .artifactNotFound(let artifactID): "The provider artifact does not exist: \(artifactID)."
        case .invalidJob(let message): message
        }
    }
}

public enum DownloadProviderTrustTier: String, Codable, CaseIterable, Hashable, Sendable {
    case officialBuiltIn
    case officialUserConfigured
    case communitySigned
    case userTrusted
}

public enum DownloadProviderSignatureAlgorithm: String, Codable, Hashable, Sendable {
    /// No cryptographic signature. Accepted only by a separately bounded local
    /// trust workflow that preserves canonical bytes and their SHA-256 digest.
    case none
    case applicationBundleSeal
    case ed25519
}

public enum DownloadPublisherVerificationKind: String, Codable, Hashable, Sendable {
    /// The application ships a digest derived from publisher-signed checksum
    /// metadata and records the publisher key fingerprint used for that proof.
    case signedChecksumDigestPinnedByApplication
    /// A future provider adapter may verify the publisher signature at refresh
    /// time and install the resulting signed provider manifest.
    case signedChecksumManifest
    case checksumOnly
    /// Exact size and SHA-256 supplied by the local management owner under an
    /// explicit trust decision. This makes no publisher-authenticity claim.
    case explicitLocalUserTrustDigest
}

public struct DownloadProviderSource: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var displayName: String
    public var url: URL
    public var allowedRedirectHosts: [String]
    public var priority: Int

    public init(
        id: String,
        displayName: String,
        url: URL,
        allowedRedirectHosts: [String] = [],
        priority: Int = 0
    ) {
        self.id = id
        self.displayName = displayName
        self.url = url
        self.allowedRedirectHosts = allowedRedirectHosts
        self.priority = priority
    }

    public func validate() throws {
        try DownloadProviderValidation.identifier(id, field: "download source identifier", maximumBytes: 128)
        try DownloadProviderValidation.text(displayName, field: "download source name", maximumBytes: 255)
        try DownloadProviderValidation.httpsURL(url, field: "download source URL")
        guard (-10_000...10_000).contains(priority), allowedRedirectHosts.count <= 16 else {
            throw DownloadProviderError.invalidManifest("A download source has invalid priority or redirect bounds.")
        }
        var hosts = Set<String>()
        for host in allowedRedirectHosts {
            let normalized = host.lowercased()
            guard DownloadProviderValidation.validHost(normalized), hosts.insert(normalized).inserted else {
                throw DownloadProviderError.invalidManifest("A download source has an invalid redirect host.")
            }
        }
        guard let sourceHost = url.host?.lowercased(),
              allowedRedirectHosts.isEmpty || hosts.contains(sourceHost) else {
            throw DownloadProviderError.invalidManifest("A download source must allow its original host.")
        }
    }
}

public struct DownloadPublisherVerification: Codable, Hashable, Sendable {
    public var kind: DownloadPublisherVerificationKind
    public var checksumDocumentURL: URL
    public var checksumSignatureURL: URL?
    public var signingKeyFingerprint: String?

    public init(
        kind: DownloadPublisherVerificationKind,
        checksumDocumentURL: URL,
        checksumSignatureURL: URL? = nil,
        signingKeyFingerprint: String? = nil
    ) {
        self.kind = kind
        self.checksumDocumentURL = checksumDocumentURL
        self.checksumSignatureURL = checksumSignatureURL
        self.signingKeyFingerprint = signingKeyFingerprint
    }

    public func validate() throws {
        try DownloadProviderValidation.httpsURL(checksumDocumentURL, field: "checksum document URL")
        try DownloadProviderValidation.httpsURL(checksumSignatureURL, field: "checksum signature URL")
        switch kind {
        case .signedChecksumDigestPinnedByApplication, .signedChecksumManifest:
            guard checksumSignatureURL != nil,
                  let signingKeyFingerprint,
                  signingKeyFingerprint.count == 40,
                  signingKeyFingerprint.utf8.allSatisfy({
                      (48...57).contains($0) || (65...70).contains($0)
                  }) else {
                throw DownloadProviderError.invalidManifest(
                    "Publisher-signed checksum metadata requires a full uppercase key fingerprint and signature URL."
                )
            }
        case .checksumOnly, .explicitLocalUserTrustDigest:
            guard checksumSignatureURL == nil, signingKeyFingerprint == nil else {
                throw DownloadProviderError.invalidManifest("Checksum-only metadata cannot claim a publisher signature.")
            }
        }
    }
}

public struct DownloadProviderArtifact: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var displayName: String
    public var product: String
    public var version: String
    public var edition: String?
    public var variant: String?
    public var architecture: MachineArchitecture
    public var family: OperatingSystemFamily
    public var filename: String
    public var byteCount: Int64
    public var sha256: String
    public var sources: [DownloadProviderSource]
    public var publisherVerification: DownloadPublisherVerification
    public var compatibleRecipeID: String?
    public var releaseNotes: String
    public var licenseURL: URL?
    public var supportsRangeRequests: Bool
    public var requiresUserInteraction: Bool

    public init(
        id: String,
        displayName: String,
        product: String,
        version: String,
        edition: String? = nil,
        variant: String? = nil,
        architecture: MachineArchitecture,
        family: OperatingSystemFamily,
        filename: String,
        byteCount: Int64,
        sha256: String,
        sources: [DownloadProviderSource],
        publisherVerification: DownloadPublisherVerification,
        compatibleRecipeID: String? = nil,
        releaseNotes: String,
        licenseURL: URL? = nil,
        supportsRangeRequests: Bool = true,
        requiresUserInteraction: Bool = false
    ) {
        self.id = id
        self.displayName = displayName
        self.product = product
        self.version = version
        self.edition = edition
        self.variant = variant
        self.architecture = architecture
        self.family = family
        self.filename = filename
        self.byteCount = byteCount
        self.sha256 = sha256
        self.sources = sources
        self.publisherVerification = publisherVerification
        self.compatibleRecipeID = compatibleRecipeID
        self.releaseNotes = releaseNotes
        self.licenseURL = licenseURL
        self.supportsRangeRequests = supportsRangeRequests
        self.requiresUserInteraction = requiresUserInteraction
    }

    public func validate() throws {
        try DownloadProviderValidation.identifier(id, field: "download artifact identifier", maximumBytes: 255)
        try DownloadProviderValidation.text(displayName, field: "download artifact name", maximumBytes: 255)
        try DownloadProviderValidation.text(product, field: "download product", maximumBytes: 255)
        try DownloadProviderValidation.text(version, field: "download product version", maximumBytes: 128)
        try DownloadProviderValidation.optionalText(edition, field: "download edition", maximumBytes: 128)
        try DownloadProviderValidation.optionalText(variant, field: "download variant", maximumBytes: 128)
        try DownloadProviderValidation.optionalIdentifier(
            compatibleRecipeID,
            field: "compatible recipe identifier",
            maximumBytes: 255
        )
        try DownloadProviderValidation.text(releaseNotes, field: "download release notes", maximumBytes: 16_384)
        try DownloadProviderValidation.httpsURL(licenseURL, field: "download license URL")
        guard architecture != .unknown,
              filename.utf8.count <= 255,
              URL(fileURLWithPath: filename).lastPathComponent == filename,
              filename.lowercased().hasSuffix(".iso"),
              byteCount > 0,
              byteCount <= 64 * 1_024 * 1_024 * 1_024,
              DownloadProviderValidation.validDigest(sha256),
              !sources.isEmpty, sources.count <= 8,
              Set(sources.map(\.id)).count == sources.count else {
            throw DownloadProviderError.invalidManifest("A download artifact has invalid file, size, digest, architecture, or sources.")
        }
        for source in sources { try source.validate() }
        try publisherVerification.validate()
    }

    public var orderedSources: [DownloadProviderSource] {
        sources.sorted {
            if $0.priority != $1.priority { return $0.priority < $1.priority }
            return $0.id < $1.id
        }
    }
}

public struct DownloadProviderManifest: Codable, Hashable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var providerID: String
    public var version: SemanticVersion
    public var displayName: String
    public var publisher: String
    public var provenance: URL
    public var trustTier: DownloadProviderTrustTier
    public var minimumAppVersion: SemanticVersion
    public var maximumAppVersion: SemanticVersion?
    public var createdAt: Date
    public var releaseNotes: String
    public var artifacts: [DownloadProviderArtifact]

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        providerID: String,
        version: SemanticVersion,
        displayName: String,
        publisher: String,
        provenance: URL,
        trustTier: DownloadProviderTrustTier,
        minimumAppVersion: SemanticVersion = SemanticVersion("0.1.0")!,
        maximumAppVersion: SemanticVersion? = nil,
        createdAt: Date,
        releaseNotes: String,
        artifacts: [DownloadProviderArtifact]
    ) {
        self.schemaVersion = schemaVersion
        self.providerID = providerID
        self.version = version
        self.displayName = displayName
        self.publisher = publisher
        self.provenance = provenance
        self.trustTier = trustTier
        self.minimumAppVersion = minimumAppVersion
        self.maximumAppVersion = maximumAppVersion
        self.createdAt = createdAt
        self.releaseNotes = releaseNotes
        self.artifacts = artifacts
    }

    public func validate(appVersion: SemanticVersion) throws {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DownloadProviderError.unsupportedSchema(schemaVersion)
        }
        try DownloadProviderValidation.identifier(providerID, field: "download provider identifier", maximumBytes: 255)
        try DownloadProviderValidation.text(displayName, field: "download provider name", maximumBytes: 255)
        try DownloadProviderValidation.text(publisher, field: "download publisher", maximumBytes: 255)
        try DownloadProviderValidation.httpsURL(provenance, field: "download provider provenance")
        try DownloadProviderValidation.text(releaseNotes, field: "download provider release notes", maximumBytes: 16_384)
        guard createdAt.timeIntervalSince1970.isFinite,
              createdAt.timeIntervalSince1970 >= 0,
              appVersion >= minimumAppVersion,
              maximumAppVersion.map({ appVersion <= $0 }) ?? true,
              !artifacts.isEmpty, artifacts.count <= 512,
              Set(artifacts.map(\.id)).count == artifacts.count else {
            throw DownloadProviderError.invalidManifest("The download-provider compatibility, date, or artifact set is invalid.")
        }
        for artifact in artifacts { try artifact.validate() }
    }

    public func artifact(id: String) throws -> DownloadProviderArtifact {
        guard let artifact = artifacts.first(where: { $0.id == id }) else {
            throw DownloadProviderError.artifactNotFound(id)
        }
        return artifact
    }
}

public struct DownloadProviderArchive: Codable, Hashable, Sendable {
    public static let currentSchemaVersion = 1
    public static let maximumCanonicalManifestBytes = 256 * 1_024

    public var schemaVersion: Int
    public var canonicalManifest: Data
    public var manifestSHA256: String
    public var signatureAlgorithm: DownloadProviderSignatureAlgorithm
    public var keyID: String
    public var signature: Data

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        canonicalManifest: Data,
        manifestSHA256: String,
        signatureAlgorithm: DownloadProviderSignatureAlgorithm,
        keyID: String,
        signature: Data
    ) {
        self.schemaVersion = schemaVersion
        self.canonicalManifest = canonicalManifest
        self.manifestSHA256 = manifestSHA256
        self.signatureAlgorithm = signatureAlgorithm
        self.keyID = keyID
        self.signature = signature
    }
}

public struct VerifiedDownloadProvider: Sendable, Equatable {
    public var manifest: DownloadProviderManifest
    public var canonicalManifest: Data
    public var manifestSHA256: String
    public var signatureAlgorithm: DownloadProviderSignatureAlgorithm
    public var keyID: String

    public init(
        manifest: DownloadProviderManifest,
        canonicalManifest: Data,
        manifestSHA256: String,
        signatureAlgorithm: DownloadProviderSignatureAlgorithm,
        keyID: String
    ) {
        self.manifest = manifest
        self.canonicalManifest = canonicalManifest
        self.manifestSHA256 = manifestSHA256
        self.signatureAlgorithm = signatureAlgorithm
        self.keyID = keyID
    }
}

public struct DownloadProviderVerificationContext: Sendable {
    public var appVersion: SemanticVersion
    public var bundledManifestDigests: [String: String]

    public init(
        appVersion: SemanticVersion = SemanticVersion("0.1.0")!,
        bundledManifestDigests: [String: String] = [:]
    ) {
        self.appVersion = appVersion
        self.bundledManifestDigests = bundledManifestDigests
    }
}

public enum DownloadProviderCanonicalizer {
    public static func encode(_ manifest: DownloadProviderManifest) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(manifest)
    }

    public static func decode(_ data: Data) throws -> DownloadProviderManifest {
        guard !data.isEmpty, data.count <= 1_048_576 else {
            throw DownloadProviderError.invalidManifest("The download-provider manifest exceeds its size bound.")
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(DownloadProviderManifest.self, from: data)
    }
}

public enum DownloadProviderVerifier {
    public static let explicitLocalUserTrustKeyID = "explicit-local-user-trust"

    public static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func verify(
        _ archive: DownloadProviderArchive,
        trustStore: RecipePackTrustStore = .init(),
        context: DownloadProviderVerificationContext
    ) throws -> VerifiedDownloadProvider {
        guard archive.schemaVersion == DownloadProviderArchive.currentSchemaVersion else {
            throw DownloadProviderError.unsupportedSchema(archive.schemaVersion)
        }
        guard archive.canonicalManifest.count <= DownloadProviderArchive.maximumCanonicalManifestBytes,
              DownloadProviderValidation.validDigest(archive.manifestSHA256),
              sha256(archive.canonicalManifest) == archive.manifestSHA256 else {
            throw DownloadProviderError.canonicalBytesMismatch
        }
        let manifest = try DownloadProviderCanonicalizer.decode(archive.canonicalManifest)
        guard try DownloadProviderCanonicalizer.encode(manifest) == archive.canonicalManifest else {
            throw DownloadProviderError.canonicalBytesMismatch
        }
        try manifest.validate(appVersion: context.appVersion)
        try DownloadProviderValidation.identifier(archive.keyID, field: "download-provider key identifier", maximumBytes: 255)
        switch archive.signatureAlgorithm {
        case .none:
            throw DownloadProviderError.signatureInvalid
        case .applicationBundleSeal:
            guard manifest.trustTier == .officialBuiltIn,
                  archive.keyID == "application-bundle",
                  archive.signature.isEmpty,
                  context.bundledManifestDigests[manifest.providerID] == archive.manifestSHA256 else {
                throw DownloadProviderError.signatureInvalid
            }
        case .ed25519:
            guard manifest.trustTier == .officialUserConfigured || manifest.trustTier == .communitySigned,
                  archive.signature.count == 64,
                  let key = trustStore.key(publisherID: manifest.publisher, keyID: archive.keyID) else {
                throw DownloadProviderError.untrustedKey(archive.keyID)
            }
            let publicKey: Curve25519.Signing.PublicKey
            do { publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: key.rawRepresentation) }
            catch { throw DownloadProviderError.untrustedKey(archive.keyID) }
            guard publicKey.isValidSignature(archive.signature, for: archive.canonicalManifest) else {
                throw DownloadProviderError.signatureInvalid
            }
        }
        return VerifiedDownloadProvider(
            manifest: manifest,
            canonicalManifest: archive.canonicalManifest,
            manifestSHA256: archive.manifestSHA256,
            signatureAlgorithm: archive.signatureAlgorithm,
            keyID: archive.keyID
        )
    }

    /// Converts explicitly user-approved metadata into immutable canonical
    /// bytes and a durable digest without making a signature or publisher-
    /// authenticity claim.
    public static func acceptExplicitLocalUserTrust(
        _ manifest: DownloadProviderManifest,
        confirmed: Bool,
        appVersion: SemanticVersion = SemanticVersion("0.1.0")!
    ) throws -> VerifiedDownloadProvider {
        guard confirmed, manifest.trustTier == .userTrusted else {
            throw DownloadProviderError.invalidManifest(
                "Installing a user-configured download source requires explicit local user trust."
            )
        }
        try manifest.validateExplicitLocalUserTrustedSource(appVersion: appVersion)
        // The persisted manifest uses whole ISO 8601 seconds. Normalize only
        // that field after validation, leaving the original approval time intact.
        var approved = manifest
        approved.createdAt = Date(timeIntervalSince1970: manifest.createdAt.timeIntervalSince1970.rounded(.down))
        let canonical = try DownloadProviderCanonicalizer.encode(approved)
        return VerifiedDownloadProvider(
            manifest: approved,
            canonicalManifest: canonical,
            manifestSHA256: sha256(canonical),
            signatureAlgorithm: .none,
            keyID: explicitLocalUserTrustKeyID
        )
    }
}

public enum DownloadDestinationMode: String, Codable, CaseIterable, Hashable, Sendable {
    case managedLibrary
    case downloadOnly
}

public enum DownloadJobState: String, Codable, CaseIterable, Hashable, Sendable {
    case queued
    case preflighting
    case downloading
    case paused
    case verifying
    case completed
    case importing
    case failed
    case cancelled
    case interrupted

    public var isTerminal: Bool {
        self == .completed || self == .failed || self == .cancelled
    }
}

public enum DownloadVerificationState: String, Codable, CaseIterable, Hashable, Sendable {
    case pending
    case verified
    case failed
}

public enum DownloadJobEventKind: String, Codable, CaseIterable, Hashable, Sendable {
    case queued
    case preflightPassed
    case sourceSelected
    case progress
    case paused
    case restarted
    case mirrorFailed
    case verificationPassed
    case importCompleted
    case completed
    case cancelled
    case failed
    case interrupted
}

public struct DownloadJobEvent: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var sequence: UInt64
    public var timestamp: Date
    public var kind: DownloadJobEventKind
    public var message: String

    public init(
        id: UUID = UUID(),
        sequence: UInt64,
        timestamp: Date = Date(),
        kind: DownloadJobEventKind,
        message: String
    ) {
        self.id = id
        self.sequence = sequence
        self.timestamp = timestamp
        self.kind = kind
        self.message = message
    }

    public func validate() throws {
        guard sequence <= UInt64(Int64.max), timestamp.timeIntervalSince1970.isFinite else {
            throw DownloadProviderError.invalidJob("A download history event has an invalid sequence or timestamp.")
        }
        try DownloadProviderValidation.text(message, field: "download history message", maximumBytes: 1_024)
    }
}

public struct DownloadJob: Codable, Hashable, Sendable, Identifiable {
    public static let maximumEvents = 16

    /// The schema-9 migration fixture records an older directory, suffix
    /// and UUID casing. Both layouts name one job. This checks the stored
    /// path only, without claiming that a file is present or safe to use.
    public var hasExpectedStagingPath: Bool {
        stagingRelativePath == "jobs/\(id.uuidString).part"
            || stagingRelativePath == "downloads/\(id.uuidString.lowercased()).partial"
    }

    public var id: UUID
    public var providerID: String
    public var providerVersion: SemanticVersion
    public var providerManifestSHA256: String
    public var artifactID: String
    public var artifactDisplayName: String
    public var filename: String
    public var destinationMode: DownloadDestinationMode
    public var automaticallyImport: Bool
    public var state: DownloadJobState
    public var verificationState: DownloadVerificationState
    public var expectedByteCount: Int64
    public var receivedByteCount: Int64
    public var expectedSHA256: String
    public var actualSHA256: String?
    public var sourceID: String?
    public var sourceURL: URL?
    public var resolvedURL: URL?
    public var etag: String?
    public var lastModified: String?
    public var retryCount: Int
    public var stagingRelativePath: String
    public var completedRelativePath: String?
    public var imageID: UUID?
    public var createdAt: Date
    public var updatedAt: Date
    public var completedAt: Date?
    public var failureCode: String?
    public var failureMessage: String?
    public var events: [DownloadJobEvent]

    public init(
        id: UUID,
        providerID: String,
        providerVersion: SemanticVersion,
        providerManifestSHA256: String,
        artifactID: String,
        artifactDisplayName: String,
        filename: String,
        destinationMode: DownloadDestinationMode,
        automaticallyImport: Bool,
        state: DownloadJobState = .queued,
        verificationState: DownloadVerificationState = .pending,
        expectedByteCount: Int64,
        receivedByteCount: Int64 = 0,
        expectedSHA256: String,
        actualSHA256: String? = nil,
        sourceID: String? = nil,
        sourceURL: URL? = nil,
        resolvedURL: URL? = nil,
        etag: String? = nil,
        lastModified: String? = nil,
        retryCount: Int = 0,
        stagingRelativePath: String,
        completedRelativePath: String? = nil,
        imageID: UUID? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        completedAt: Date? = nil,
        failureCode: String? = nil,
        failureMessage: String? = nil,
        events: [DownloadJobEvent] = []
    ) {
        self.id = id
        self.providerID = providerID
        self.providerVersion = providerVersion
        self.providerManifestSHA256 = providerManifestSHA256
        self.artifactID = artifactID
        self.artifactDisplayName = artifactDisplayName
        self.filename = filename
        self.destinationMode = destinationMode
        self.automaticallyImport = automaticallyImport
        self.state = state
        self.verificationState = verificationState
        self.expectedByteCount = expectedByteCount
        self.receivedByteCount = receivedByteCount
        self.expectedSHA256 = expectedSHA256
        self.actualSHA256 = actualSHA256
        self.sourceID = sourceID
        self.sourceURL = sourceURL
        self.resolvedURL = resolvedURL
        self.etag = etag
        self.lastModified = lastModified
        self.retryCount = retryCount
        self.stagingRelativePath = stagingRelativePath
        self.completedRelativePath = completedRelativePath
        self.imageID = imageID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.completedAt = completedAt
        self.failureCode = failureCode
        self.failureMessage = failureMessage
        self.events = events
    }

    public func validate() throws {
        try DownloadProviderValidation.identifier(providerID, field: "download job provider", maximumBytes: 255)
        try DownloadProviderValidation.identifier(artifactID, field: "download job artifact", maximumBytes: 255)
        try DownloadProviderValidation.text(artifactDisplayName, field: "download job artifact name", maximumBytes: 255)
        try DownloadProviderValidation.optionalIdentifier(sourceID, field: "download source identifier", maximumBytes: 128)
        try DownloadProviderValidation.optionalText(etag, field: "download ETag", maximumBytes: 512)
        try DownloadProviderValidation.optionalText(lastModified, field: "download Last-Modified", maximumBytes: 128)
        try DownloadProviderValidation.optionalText(failureCode, field: "download failure code", maximumBytes: 128)
        try DownloadProviderValidation.optionalText(failureMessage, field: "download failure message", maximumBytes: 2_048)
        try DownloadProviderValidation.httpsURL(sourceURL, field: "download source URL")
        try DownloadProviderValidation.httpsURL(resolvedURL, field: "download resolved URL")
        // History removal consumes these paths. A relative path inside
        // Downloads can still identify a different job or a different ISO.
        guard DownloadProviderValidation.validDigest(providerManifestSHA256),
              DownloadProviderValidation.validDigest(expectedSHA256),
              actualSHA256.map(DownloadProviderValidation.validDigest) ?? true,
              filename.utf8.count <= 255, !filename.utf8.contains(0),
              URL(fileURLWithPath: filename).lastPathComponent == filename,
              filename.lowercased().hasSuffix(".iso"),
              expectedByteCount > 0,
              receivedByteCount >= 0,
              receivedByteCount <= expectedByteCount,
              (0...16).contains(retryCount),
              hasExpectedStagingPath,
              completedRelativePath.map({
                  DownloadProviderValidation.validRelativePath($0)
                      && $0.utf8.elementsEqual("completed/\(id.uuidString)/\(filename)".utf8)
              }) ?? true,
              createdAt.timeIntervalSince1970.isFinite,
              updatedAt.timeIntervalSince1970.isFinite,
              updatedAt >= createdAt,
              events.count <= Self.maximumEvents,
              Set(events.map(\.id)).count == events.count,
              Set(events.map(\.sequence)).count == events.count else {
            throw DownloadProviderError.invalidJob("A download job has invalid identity, size, path, digest, or history metadata.")
        }
        if let completedAt {
            guard completedAt.timeIntervalSince1970.isFinite, completedAt >= createdAt, state.isTerminal else {
                throw DownloadProviderError.invalidJob("Only a terminal download job may have a completion date.")
            }
        } else if state.isTerminal {
            throw DownloadProviderError.invalidJob("A terminal download job requires a completion date.")
        }
        guard (failureCode == nil) == (failureMessage == nil),
              (state == .failed) == (failureCode != nil),
              (verificationState == .verified) == (actualSHA256 == expectedSHA256),
              !automaticallyImport || destinationMode == .managedLibrary else {
            throw DownloadProviderError.invalidJob("A download job has inconsistent failure, verification, or destination state.")
        }
        if state == .completed {
            guard verificationState == .verified, receivedByteCount == expectedByteCount else {
                throw DownloadProviderError.invalidJob("A completed download must have exact verified bytes.")
            }
        }
        for event in events { try event.validate() }
    }
}

public struct DownloadListing: Codable, Hashable, Sendable {
    public static let maximumProviders = 32
    public static let maximumSignedOrBuiltInProviders = 4
    public static let maximumJobs = 32

    public var revision: UInt64
    public var providers: [DownloadProviderManifest]
    public var providerManifestSHA256: [String: String]
    public var jobs: [DownloadJob]

    public init(
        revision: UInt64 = 0,
        providers: [DownloadProviderManifest] = [],
        providerManifestSHA256: [String: String] = [:],
        jobs: [DownloadJob] = []
    ) {
        self.revision = revision
        self.providers = providers
        self.providerManifestSHA256 = providerManifestSHA256
        self.jobs = jobs
    }

    public func validate(appVersion: SemanticVersion = SemanticVersion("0.1.0")!) throws {
        guard revision <= UInt64(Int64.max),
              providers.count <= Self.maximumProviders,
              providers.filter({ $0.trustTier != .userTrusted }).count <= Self.maximumSignedOrBuiltInProviders,
              jobs.count <= Self.maximumJobs,
              Set(providers.map(\.providerID)).count == providers.count,
              Set(jobs.map(\.id)).count == jobs.count,
              Set(providerManifestSHA256.keys) == Set(providers.map(\.providerID)) else {
            throw DownloadProviderError.invalidJob("The download listing is invalid or exceeds its bound.")
        }
        for provider in providers {
            if provider.trustTier == .userTrusted {
                try provider.validateExplicitLocalUserTrustedSource(appVersion: appVersion)
            } else {
                try provider.validate(appVersion: appVersion)
            }
            guard let digest = providerManifestSHA256[provider.providerID],
                  DownloadProviderValidation.validDigest(digest) else {
                throw DownloadProviderError.invalidManifest("A listed provider has no valid manifest digest.")
            }
        }
        for job in jobs { try job.validate() }
    }
}

public struct DownloadListingRequest: Codable, Hashable, Sendable {
    public init() {}

    public func validate() throws {}
}

public struct UserTrustedDownloadSourceInstallRequest: Codable, Hashable, Sendable {
    public static let providerIDPrefix = "org.pxestudio.user-source."
    public static let providerVersion = SemanticVersion("1.0.0")!
    public static let publisher = "Local user-configured source"
    public static let artifactID = "iso"
    public static let artifactVersion = "User configured"
    public static let directSourceID = "direct-https"
    public static let manifestReleaseNotes = "Explicitly trusted local metadata. Exact byte count and SHA-256 are enforced; publisher authenticity is not asserted."
    public static let artifactReleaseNotes = "PXEase will accept the ISO only after its exact size and SHA-256 match this explicitly trusted metadata."
    public static let sourceDisplayName = "User-configured HTTPS source"

    public var sourceID: UUID
    public var displayName: String
    public var sourceURL: URL
    public var provenanceURL: URL
    public var filename: String?
    public var exactByteCount: Int64
    public var sha256: String
    public var allowedRedirectHosts: [String]
    public var architecture: MachineArchitecture
    public var family: OperatingSystemFamily
    public var supportsRangeRequests: Bool
    public var trustedAt: Date
    public var confirmsLocalUserTrust: Bool
    public var expectedRevision: UInt64

    public init(
        sourceID: UUID = UUID(),
        displayName: String,
        sourceURL: URL,
        provenanceURL: URL,
        filename: String? = nil,
        exactByteCount: Int64,
        sha256: String,
        allowedRedirectHosts: [String],
        architecture: MachineArchitecture,
        family: OperatingSystemFamily = .custom,
        supportsRangeRequests: Bool = true,
        trustedAt: Date = Date(),
        confirmsLocalUserTrust: Bool,
        expectedRevision: UInt64
    ) {
        self.sourceID = sourceID
        self.displayName = displayName
        self.sourceURL = sourceURL
        self.provenanceURL = provenanceURL
        self.filename = filename
        self.exactByteCount = exactByteCount
        self.sha256 = sha256
        self.allowedRedirectHosts = allowedRedirectHosts
        self.architecture = architecture
        self.family = family
        self.supportsRangeRequests = supportsRangeRequests
        self.trustedAt = trustedAt
        self.confirmsLocalUserTrust = confirmsLocalUserTrust
        self.expectedRevision = expectedRevision
    }

    public var providerID: String {
        Self.providerIDPrefix + sourceID.uuidString.lowercased()
    }

    public var resolvedFilename: String {
        filename ?? sourceURL.lastPathComponent
    }

    public func validate() throws {
        try DownloadProviderValidation.text(displayName, field: "user download source name", maximumBytes: 255)
        try DownloadProviderValidation.httpsURL(sourceURL, field: "user download source URL")
        try DownloadProviderValidation.httpsURL(provenanceURL, field: "user download provenance URL")
        try DownloadProviderValidation.identifier(providerID, field: "user download provider identifier", maximumBytes: 255)

        guard confirmsLocalUserTrust,
              expectedRevision <= UInt64(Int64.max),
              trustedAt.timeIntervalSince1970.isFinite,
              trustedAt.timeIntervalSince1970 >= 0,
              architecture != .unknown,
              family != .unknown,
              exactByteCount > 0,
              exactByteCount <= 64 * 1_024 * 1_024 * 1_024,
              DownloadProviderValidation.validDigest(sha256),
              hasNoUserTrustedURLQueryOrFragment(sourceURL),
              hasNoUserTrustedURLQueryOrFragment(provenanceURL),
              resolvedFilename.utf8.count <= 255,
              URL(fileURLWithPath: resolvedFilename).lastPathComponent == resolvedFilename,
              resolvedFilename.lowercased().hasSuffix(".iso"),
              !allowedRedirectHosts.isEmpty,
              allowedRedirectHosts.count <= 16,
              let sourceHost = sourceURL.host?.lowercased(),
              normalizedUserTrustedURLIdentity(sourceURL) != normalizedUserTrustedURLIdentity(provenanceURL),
              !provenanceURL.path.lowercased().hasSuffix(".iso") else {
            throw DownloadProviderError.invalidManifest(
                "A user download source requires explicit trust, exact bounded metadata, a safe ISO filename, and credential-free HTTPS URLs without persisted query or fragment data."
            )
        }

        var normalizedHosts = Set<String>()
        for host in allowedRedirectHosts {
            let normalized = host.lowercased()
            guard DownloadProviderValidation.validHost(normalized),
                  host == normalized,
                  normalizedHosts.insert(normalized).inserted else {
                throw DownloadProviderError.invalidManifest(
                    "User download redirect hosts must be unique lowercase host names."
                )
            }
        }
        guard normalizedHosts.contains(sourceHost) else {
            throw DownloadProviderError.invalidManifest(
                "The redirect-host policy must explicitly include the source host."
            )
        }
    }

    public func verifiedProvider(
        appVersion: SemanticVersion = SemanticVersion("0.1.0")!
    ) throws -> VerifiedDownloadProvider {
        try validate()
        let manifest = DownloadProviderManifest(
            providerID: providerID,
            version: Self.providerVersion,
            displayName: displayName,
            publisher: Self.publisher,
            provenance: provenanceURL,
            trustTier: .userTrusted,
            createdAt: trustedAt,
            releaseNotes: Self.manifestReleaseNotes,
            artifacts: [
                DownloadProviderArtifact(
                    id: Self.artifactID,
                    displayName: displayName,
                    product: displayName,
                    version: Self.artifactVersion,
                    architecture: architecture,
                    family: family,
                    filename: resolvedFilename,
                    byteCount: exactByteCount,
                    sha256: sha256,
                    sources: [
                        DownloadProviderSource(
                            id: Self.directSourceID,
                            displayName: Self.sourceDisplayName,
                            url: sourceURL,
                            allowedRedirectHosts: allowedRedirectHosts
                        ),
                    ],
                    publisherVerification: DownloadPublisherVerification(
                        kind: .explicitLocalUserTrustDigest,
                        checksumDocumentURL: provenanceURL
                    ),
                    releaseNotes: Self.artifactReleaseNotes,
                    supportsRangeRequests: supportsRangeRequests
                ),
            ]
        )
        return try DownloadProviderVerifier.acceptExplicitLocalUserTrust(
            manifest,
            confirmed: confirmsLocalUserTrust,
            appVersion: appVersion
        )
    }

}

public extension DownloadProviderManifest {
    func validateExplicitLocalUserTrustedSource(
        appVersion: SemanticVersion = SemanticVersion("0.1.0")!
    ) throws {
        try validate(appVersion: appVersion)
        let suffix = String(providerID.dropFirst(UserTrustedDownloadSourceInstallRequest.providerIDPrefix.count))
        guard trustTier == .userTrusted,
              providerID.hasPrefix(UserTrustedDownloadSourceInstallRequest.providerIDPrefix),
              providerID == providerID.lowercased(),
              UUID(uuidString: suffix) != nil,
              version == UserTrustedDownloadSourceInstallRequest.providerVersion,
              publisher == UserTrustedDownloadSourceInstallRequest.publisher,
              releaseNotes == UserTrustedDownloadSourceInstallRequest.manifestReleaseNotes,
              artifacts.count == 1,
              let artifact = artifacts.first,
              artifact.id == UserTrustedDownloadSourceInstallRequest.artifactID,
              artifact.displayName == displayName,
              artifact.product == displayName,
              artifact.version == UserTrustedDownloadSourceInstallRequest.artifactVersion,
              artifact.edition == nil,
              artifact.variant == nil,
              artifact.architecture != .unknown,
              artifact.family != .unknown,
              artifact.compatibleRecipeID == nil,
              artifact.licenseURL == nil,
              !artifact.requiresUserInteraction,
              artifact.releaseNotes == UserTrustedDownloadSourceInstallRequest.artifactReleaseNotes,
              artifact.sources.count == 1,
              let source = artifact.sources.first,
              source.id == UserTrustedDownloadSourceInstallRequest.directSourceID,
              source.displayName == UserTrustedDownloadSourceInstallRequest.sourceDisplayName,
              source.priority == 0,
              !source.allowedRedirectHosts.isEmpty,
              source.allowedRedirectHosts.contains(source.url.host?.lowercased() ?? ""),
              source.allowedRedirectHosts.allSatisfy({ $0 == $0.lowercased() }),
              artifact.publisherVerification.kind == .explicitLocalUserTrustDigest,
              artifact.publisherVerification.checksumDocumentURL == provenance,
              artifact.publisherVerification.checksumSignatureURL == nil,
              artifact.publisherVerification.signingKeyFingerprint == nil,
              hasNoUserTrustedURLQueryOrFragment(provenance),
              hasNoUserTrustedURLQueryOrFragment(source.url),
              normalizedUserTrustedURLIdentity(source.url) != normalizedUserTrustedURLIdentity(provenance),
              !provenance.path.lowercased().hasSuffix(".iso") else {
            throw DownloadProviderError.invalidManifest(
                "The installed user-trusted download source does not match the bounded explicit-local-trust shape."
            )
        }
    }

}

private func hasNoUserTrustedURLQueryOrFragment(_ url: URL) -> Bool {
    guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
    return components.query == nil && components.percentEncodedQuery == nil && components.fragment == nil
}

private func normalizedUserTrustedURLIdentity(_ url: URL) -> String? {
    guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
    components.scheme = components.scheme?.lowercased()
    components.host = components.host?.lowercased()
    if components.port == 443 { components.port = nil }
    if components.percentEncodedPath.isEmpty { components.percentEncodedPath = "/" }
    return components.string
}

public struct UserTrustedDownloadSourceRemovalRequest: Codable, Hashable, Sendable {
    public var sourceID: UUID
    public var expectedRevision: UInt64

    public init(sourceID: UUID, expectedRevision: UInt64) {
        self.sourceID = sourceID
        self.expectedRevision = expectedRevision
    }

    public var providerID: String {
        UserTrustedDownloadSourceInstallRequest.providerIDPrefix + sourceID.uuidString.lowercased()
    }

    public func validate() throws {
        try DownloadProviderValidation.identifier(providerID, field: "user download provider identifier", maximumBytes: 255)
        guard expectedRevision <= UInt64(Int64.max) else {
            throw DownloadProviderError.invalidManifest("The user download source removal revision is invalid.")
        }
    }
}

public struct DownloadJobMutationResult: Codable, Hashable, Sendable {
    public var commandID: UUID
    public var listing: DownloadListing

    public init(commandID: UUID, listing: DownloadListing) {
        self.commandID = commandID
        self.listing = listing
    }

    public func validate(commandID expectedCommandID: UUID) throws {
        guard commandID == expectedCommandID else {
            throw DownloadProviderError.invalidJob("The download result command ID does not match its request.")
        }
        try listing.validate()
    }
}

public typealias DownloadSourceMutationResult = DownloadJobMutationResult

public struct DownloadJobCreationRequest: Codable, Hashable, Sendable {
    public var providerID: String
    public var providerVersion: SemanticVersion
    public var artifactID: String
    public var destinationMode: DownloadDestinationMode
    public var automaticallyImport: Bool
    public var expectedRevision: UInt64

    public init(
        providerID: String,
        providerVersion: SemanticVersion,
        artifactID: String,
        destinationMode: DownloadDestinationMode = .managedLibrary,
        automaticallyImport: Bool = true,
        expectedRevision: UInt64
    ) {
        self.providerID = providerID
        self.providerVersion = providerVersion
        self.artifactID = artifactID
        self.destinationMode = destinationMode
        self.automaticallyImport = automaticallyImport
        self.expectedRevision = expectedRevision
    }

    public func validate() throws {
        try DownloadProviderValidation.identifier(providerID, field: "download provider", maximumBytes: 255)
        try DownloadProviderValidation.identifier(artifactID, field: "download artifact", maximumBytes: 255)
        guard expectedRevision <= UInt64(Int64.max),
              !automaticallyImport || destinationMode == .managedLibrary else {
            throw DownloadProviderError.invalidJob("The download creation request is invalid.")
        }
    }
}

public enum DownloadJobControlAction: String, Codable, CaseIterable, Hashable, Sendable {
    case pause
    case resume
    case cancel
    case retry
    case removeHistory
}

public struct DownloadJobControlRequest: Codable, Hashable, Sendable {
    public var jobID: UUID
    public var action: DownloadJobControlAction
    public var keepReusablePartial: Bool
    public var expectedRevision: UInt64

    public init(
        jobID: UUID,
        action: DownloadJobControlAction,
        keepReusablePartial: Bool = false,
        expectedRevision: UInt64
    ) {
        self.jobID = jobID
        self.action = action
        self.keepReusablePartial = keepReusablePartial
        self.expectedRevision = expectedRevision
    }

    public func validate() throws {
        guard expectedRevision <= UInt64(Int64.max),
              action == .cancel || !keepReusablePartial else {
            throw DownloadProviderError.invalidJob("The download control request is invalid.")
        }
    }
}

private enum DownloadProviderValidation {
    static func identifier(_ value: String, field: String, maximumBytes: Int) throws {
        guard !value.isEmpty, value != ".", value != "..", value.utf8.count <= maximumBytes,
              value.utf8.allSatisfy({
                  (48...57).contains($0) || (65...90).contains($0) ||
                  (97...122).contains($0) || $0 == 46 || $0 == 45 || $0 == 95
              }) else {
            throw DownloadProviderError.invalidManifest("The \(field) is invalid.")
        }
    }

    static func optionalIdentifier(_ value: String?, field: String, maximumBytes: Int) throws {
        if let value { try identifier(value, field: field, maximumBytes: maximumBytes) }
    }

    static func text(_ value: String, field: String, maximumBytes: Int) throws {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              value.utf8.count <= maximumBytes,
              !value.contains("\0") else {
            throw DownloadProviderError.invalidManifest("The \(field) is invalid.")
        }
    }

    static func optionalText(_ value: String?, field: String, maximumBytes: Int) throws {
        if let value { try text(value, field: field, maximumBytes: maximumBytes) }
    }

    static func httpsURL(_ value: URL?, field: String) throws {
        guard let value else { return }
        guard let components = URLComponents(url: value, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "https",
              let host = components.host?.lowercased(), validHost(host),
              components.user == nil, components.password == nil,
              components.fragment == nil,
              value.absoluteString.utf8.count <= 2_048 else {
            throw DownloadProviderError.invalidManifest("The \(field) must be a bounded credential-free HTTPS URL.")
        }
    }

    static func validHost(_ host: String) -> Bool {
        !host.isEmpty && host.utf8.count <= 253 && host.utf8.allSatisfy {
            (48...57).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 46
        }
    }

    static func validDigest(_ value: String) -> Bool {
        value.count == 64 && value.utf8.allSatisfy {
            (48...57).contains($0) || (97...102).contains($0)
        }
    }

    static func validRelativePath(_ value: String) -> Bool {
        guard !value.isEmpty, value.utf8.count <= 1_024, !value.hasPrefix("/"),
              !value.contains("\\"), !value.contains("\0") else { return false }
        let parts = value.split(separator: "/", omittingEmptySubsequences: false)
        return parts.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }
}

public extension DownloadProviderManifest {
    static let builtInUbuntu: DownloadProviderManifest = {
        let releaseRoot = URL(string: "https://releases.ubuntu.com/noble/")!
        let olderReleaseRoot = URL(string: "https://releases.ubuntu.com/jammy/")!
        return DownloadProviderManifest(
            providerID: "org.pxestudio.ubuntu-official",
            version: SemanticVersion("1.1.0")!,
            displayName: "Ubuntu official images",
            publisher: "Canonical Ltd.",
            provenance: releaseRoot,
            trustTier: .officialBuiltIn,
            createdAt: Date(timeIntervalSince1970: 1_770_907_582),
            releaseNotes: "Canonical Ubuntu 24.04.4 LTS and older 22.04.5 LTS installation media with publisher-signed checksum provenance.",
            artifacts: [
                DownloadProviderArtifact(
                    id: "ubuntu-24.04.4-desktop-amd64",
                    displayName: "Ubuntu 24.04.4 LTS Desktop",
                    product: "Ubuntu",
                    version: "24.04.4",
                    edition: "Desktop",
                    variant: "LTS",
                    architecture: .x86_64,
                    family: .ubuntu,
                    filename: "ubuntu-24.04.4-desktop-amd64.iso",
                    byteCount: 6_655_619_072,
                    sha256: "3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e",
                    sources: [
                        DownloadProviderSource(
                            id: "canonical-releases",
                            displayName: "Canonical releases",
                            url: releaseRoot.appendingPathComponent("ubuntu-24.04.4-desktop-amd64.iso"),
                            allowedRedirectHosts: ["releases.ubuntu.com"],
                            priority: 0
                        ),
                    ],
                    publisherVerification: DownloadPublisherVerification(
                        kind: .signedChecksumDigestPinnedByApplication,
                        checksumDocumentURL: releaseRoot.appendingPathComponent("SHA256SUMS"),
                        checksumSignatureURL: releaseRoot.appendingPathComponent("SHA256SUMS.gpg"),
                        signingKeyFingerprint: "843938DF228D22F7B3742BC0D94AA3F0EFE21092"
                    ),
                    compatibleRecipeID: "org.pxestudio.ubuntu.lts",
                    releaseNotes: "Ubuntu 24.04.4 LTS Noble Numbat desktop image for AMD64 systems.",
                    licenseURL: URL(string: "https://ubuntu.com/legal/intellectual-property-policy"),
                    supportsRangeRequests: true
                ),
                DownloadProviderArtifact(
                    id: "ubuntu-22.04.5-desktop-amd64",
                    displayName: "Ubuntu 22.04.5 LTS Desktop",
                    product: "Ubuntu",
                    version: "22.04.5",
                    edition: "Desktop",
                    variant: "LTS · older release",
                    architecture: .x86_64,
                    family: .ubuntu,
                    filename: "ubuntu-22.04.5-desktop-amd64.iso",
                    byteCount: 4_762_707_968,
                    sha256: "bfd1cee02bc4f35db939e69b934ba49a39a378797ce9aee20f6e3e3e728fefbf",
                    sources: [
                        DownloadProviderSource(
                            id: "canonical-releases",
                            displayName: "Canonical releases",
                            url: olderReleaseRoot.appendingPathComponent("ubuntu-22.04.5-desktop-amd64.iso"),
                            allowedRedirectHosts: ["releases.ubuntu.com"],
                            priority: 0
                        ),
                    ],
                    publisherVerification: DownloadPublisherVerification(
                        kind: .signedChecksumDigestPinnedByApplication,
                        checksumDocumentURL: olderReleaseRoot.appendingPathComponent("SHA256SUMS"),
                        checksumSignatureURL: olderReleaseRoot.appendingPathComponent("SHA256SUMS.gpg"),
                        signingKeyFingerprint: "843938DF228D22F7B3742BC0D94AA3F0EFE21092"
                    ),
                    compatibleRecipeID: nil,
                    releaseNotes: "Older Ubuntu 22.04.5 LTS Jammy desktop image. Download provenance is verified; PXEase keeps this older release Action Required until its image-specific recipe and client qualification are retained.",
                    licenseURL: URL(string: "https://ubuntu.com/legal/intellectual-property-policy"),
                    supportsRangeRequests: true
                ),
            ]
        )
    }()

    static func builtInUbuntuArchive() throws -> DownloadProviderArchive {
        let canonical = try DownloadProviderCanonicalizer.encode(.builtInUbuntu)
        return DownloadProviderArchive(
            canonicalManifest: canonical,
            manifestSHA256: DownloadProviderVerifier.sha256(canonical),
            signatureAlgorithm: .applicationBundleSeal,
            keyID: "application-bundle",
            signature: Data()
        )
    }

    static func verifiedBuiltInUbuntu(
        appVersion: SemanticVersion = SemanticVersion("0.1.0")!
    ) throws -> VerifiedDownloadProvider {
        let archive = try builtInUbuntuArchive()
        return try DownloadProviderVerifier.verify(
            archive,
            context: DownloadProviderVerificationContext(
                appVersion: appVersion,
                bundledManifestDigests: [builtInUbuntu.providerID: archive.manifestSHA256]
            )
        )
    }

    /// Debian and Arch are intentionally offered as official download
    /// sources even though their current bundled recipes remain
    /// Action Required. Download provenance and image readiness are separate
    /// gates: a verified download must never be mistaken for client-menu
    /// qualification.
    static let builtInDebian: DownloadProviderManifest = {
        let releaseRoot = URL(string: "https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/")!
        return DownloadProviderManifest(
            providerID: "org.pxestudio.debian-official",
            version: SemanticVersion("1.0.0")!,
            displayName: "Debian official images",
            publisher: "The Debian Project",
            provenance: URL(string: "https://www.debian.org/download.en.html")!,
            trustTier: .officialBuiltIn,
            createdAt: Date(timeIntervalSince1970: 1_780_000_000),
            releaseNotes: "Debian 13.6.0 amd64 netinst media with publisher-signed checksum provenance. PXEase keeps Debian Action Required until its image-specific recipe and client qualification are retained.",
            artifacts: [
                DownloadProviderArtifact(
                    id: "debian-13.6.0-netinst-amd64",
                    displayName: "Debian 13.6.0 netinst (amd64)",
                    product: "Debian",
                    version: "13.6.0",
                    edition: "netinst",
                    variant: "stable",
                    architecture: .x86_64,
                    family: .debian,
                    filename: "debian-13.6.0-amd64-netinst.iso",
                    byteCount: 791_674_880,
                    sha256: "65273beed27b2df543b68b65630ba525cfbad8df2b12035732b2dff87d6664e7",
                    sources: [
                        DownloadProviderSource(
                            id: "debian-cdimage",
                            displayName: "Debian CD image service",
                            url: releaseRoot.appendingPathComponent("debian-13.6.0-amd64-netinst.iso"),
                            // cdimage.debian.org selects a concrete Debian
                            // mirror. Keep the redirect bounded to the
                            // observed official mirror host rather than
                            // allowing arbitrary mirror expansion.
                            allowedRedirectHosts: ["cdimage.debian.org", "saimei.ftp.acc.umu.se"],
                            priority: 0
                        ),
                    ],
                    publisherVerification: DownloadPublisherVerification(
                        kind: .signedChecksumDigestPinnedByApplication,
                        checksumDocumentURL: releaseRoot.appendingPathComponent("SHA256SUMS"),
                        checksumSignatureURL: releaseRoot.appendingPathComponent("SHA256SUMS.sign"),
                        signingKeyFingerprint: "10460DAD76165AD81FBC0CE9988021A964E6EA7D"
                    ),
                    compatibleRecipeID: "org.pxestudio.debian.stable",
                    releaseNotes: "Debian 13.6.0 stable amd64 network installer. The media is download-verifiable; PXEase does not advertise it until the Debian recipe and client qualification gates pass.",
                    licenseURL: URL(string: "https://www.debian.org/legal/licenses/")!,
                    supportsRangeRequests: true
                ),
            ]
        )
    }()

    static let builtInArchLinux: DownloadProviderManifest = {
        let releaseRoot = URL(string: "https://geo.mirror.pkgbuild.com/iso/2026.08.01/")!
        return DownloadProviderManifest(
            providerID: "org.pxestudio.archlinux-official",
            version: SemanticVersion("1.0.0")!,
            displayName: "Arch Linux official images",
            publisher: "Arch Linux",
            provenance: URL(string: "https://archlinux.org/download/")!,
            trustTier: .officialBuiltIn,
            createdAt: Date(timeIntervalSince1970: 1_780_000_000),
            releaseNotes: "Arch Linux 2026.08.01 x86-64 installation media with publisher-signed checksum provenance. PXEase keeps Arch Linux Action Required until its complete archiso payload strategy and client qualification are retained.",
            artifacts: [
                DownloadProviderArtifact(
                    id: "archlinux-2026.08.01-x86_64",
                    displayName: "Arch Linux 2026.08.01 (x86-64)",
                    product: "Arch Linux",
                    version: "2026.08.01",
                    edition: "Install media",
                    variant: "x86-64",
                    architecture: .x86_64,
                    family: .archLinux,
                    filename: "archlinux-2026.08.01-x86_64.iso",
                    byteCount: 1_597_014_016,
                    sha256: "4e82dced1c4fd3e498b22a853f8db2a4d262d32b97e7e07d97390d9e425ffe5e",
                    sources: [
                        DownloadProviderSource(
                            id: "arch-geo-mirror",
                            displayName: "Arch geo mirror",
                            url: releaseRoot.appendingPathComponent("archlinux-2026.08.01-x86_64.iso"),
                            allowedRedirectHosts: ["geo.mirror.pkgbuild.com"],
                            priority: 0
                        ),
                    ],
                    publisherVerification: DownloadPublisherVerification(
                        kind: .signedChecksumDigestPinnedByApplication,
                        checksumDocumentURL: releaseRoot.appendingPathComponent("sha256sums.txt"),
                        checksumSignatureURL: releaseRoot.appendingPathComponent("archlinux-2026.08.01-x86_64.iso.sig"),
                        signingKeyFingerprint: "3E80CA1A8B89F69CBA57D98A76A5EF9054449A5C"
                    ),
                    compatibleRecipeID: "org.pxestudio.archlinux",
                    releaseNotes: "Arch Linux 2026.08.01 x86-64 install media. The ISO digest and detached ISO signature are pinned to official release metadata; PXEase does not claim a publishable archiso payload.",
                    licenseURL: URL(string: "https://wiki.archlinux.org/title/License")!,
                    supportsRangeRequests: true
                ),
            ]
        )
    }()

    static func builtInDebianArchive() throws -> DownloadProviderArchive {
        let canonical = try DownloadProviderCanonicalizer.encode(.builtInDebian)
        return DownloadProviderArchive(
            canonicalManifest: canonical,
            manifestSHA256: DownloadProviderVerifier.sha256(canonical),
            signatureAlgorithm: .applicationBundleSeal,
            keyID: "application-bundle",
            signature: Data()
        )
    }

    static func builtInArchLinuxArchive() throws -> DownloadProviderArchive {
        let canonical = try DownloadProviderCanonicalizer.encode(.builtInArchLinux)
        return DownloadProviderArchive(
            canonicalManifest: canonical,
            manifestSHA256: DownloadProviderVerifier.sha256(canonical),
            signatureAlgorithm: .applicationBundleSeal,
            keyID: "application-bundle",
            signature: Data()
        )
    }

    static func verifiedBuiltInDebian(
        appVersion: SemanticVersion = SemanticVersion("0.1.0")!
    ) throws -> VerifiedDownloadProvider {
        let archive = try builtInDebianArchive()
        return try DownloadProviderVerifier.verify(
            archive,
            context: DownloadProviderVerificationContext(
                appVersion: appVersion,
                bundledManifestDigests: [builtInDebian.providerID: archive.manifestSHA256]
            )
        )
    }

    static func verifiedBuiltInArchLinux(
        appVersion: SemanticVersion = SemanticVersion("0.1.0")!
    ) throws -> VerifiedDownloadProvider {
        let archive = try builtInArchLinuxArchive()
        return try DownloadProviderVerifier.verify(
            archive,
            context: DownloadProviderVerificationContext(
                appVersion: appVersion,
                bundledManifestDigests: [builtInArchLinux.providerID: archive.manifestSHA256]
            )
        )
    }

    static func verifiedBuiltInOfficialCatalog(
        appVersion: SemanticVersion = SemanticVersion("0.1.0")!
    ) throws -> [VerifiedDownloadProvider] {
        try [
            verifiedBuiltInUbuntu(appVersion: appVersion),
            verifiedBuiltInDebian(appVersion: appVersion),
            verifiedBuiltInArchLinux(appVersion: appVersion),
        ]
    }
}
