import CryptoKit
import Foundation

public struct SemanticVersion: Codable, Hashable, Comparable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: [String]
    public let buildMetadata: [String]

    public init?(_ value: String) {
        let metadataParts = value.split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false)
        guard metadataParts.count <= 2 else { return nil }
        let versionAndPrerelease = metadataParts[0].split(
            separator: "-",
            maxSplits: 1,
            omittingEmptySubsequences: false
        )
        let components = versionAndPrerelease[0].split(separator: ".", omittingEmptySubsequences: false)
        guard components.count == 3,
              let major = Self.parseCoreIdentifier(components[0]),
              let minor = Self.parseCoreIdentifier(components[1]),
              let patch = Self.parseCoreIdentifier(components[2]) else { return nil }
        let prerelease = versionAndPrerelease.count == 2
            ? versionAndPrerelease[1].split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            : []
        let build = metadataParts.count == 2
            ? metadataParts[1].split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            : []
        guard Self.validIdentifiers(prerelease, rejectNumericLeadingZero: true),
              Self.validIdentifiers(build, rejectNumericLeadingZero: false) else { return nil }
        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prerelease
        self.buildMetadata = build
    }

    public var description: String {
        var value = "\(major).\(minor).\(patch)"
        if !prerelease.isEmpty { value += "-" + prerelease.joined(separator: ".") }
        if !buildMetadata.isEmpty { value += "+" + buildMetadata.joined(separator: ".") }
        return value
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        let leftCore = [lhs.major, lhs.minor, lhs.patch]
        let rightCore = [rhs.major, rhs.minor, rhs.patch]
        if leftCore != rightCore { return leftCore.lexicographicallyPrecedes(rightCore) }
        if lhs.prerelease.isEmpty { return false }
        if rhs.prerelease.isEmpty { return true }
        for index in 0..<min(lhs.prerelease.count, rhs.prerelease.count) {
            let left = lhs.prerelease[index]
            let right = rhs.prerelease[index]
            if left == right { continue }
            let leftIsNumeric = left.utf8.allSatisfy { (48...57).contains($0) }
            let rightIsNumeric = right.utf8.allSatisfy { (48...57).contains($0) }
            if leftIsNumeric, rightIsNumeric {
                if left.utf8.count != right.utf8.count { return left.utf8.count < right.utf8.count }
                return left < right
            }
            if leftIsNumeric { return true }
            if rightIsNumeric { return false }
            return left < right
        }
        return lhs.prerelease.count < rhs.prerelease.count
    }

    private static func parseCoreIdentifier(_ value: Substring) -> Int? {
        guard !value.isEmpty,
              value.utf8.allSatisfy({ (48...57).contains($0) }),
              (value == "0" || value.first != "0") else { return nil }
        return Int(value)
    }

    private static func validIdentifiers(_ values: [String], rejectNumericLeadingZero: Bool) -> Bool {
        values.allSatisfy { value in
            guard !value.isEmpty,
                  value.utf8.count <= 64,
                  value.utf8.allSatisfy({ byte in
                      (48...57).contains(byte) ||
                      (65...90).contains(byte) ||
                      (97...122).contains(byte) ||
                      byte == 45
                  }) else { return false }
            let numeric = value.utf8.allSatisfy { (48...57).contains($0) }
            return !rejectNumericLeadingZero || !numeric || value == "0" || value.first != "0"
        }
    }

    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        guard let parsed = Self(value) else {
            throw DecodingError.dataCorruptedError(
                in: try decoder.singleValueContainer(),
                debugDescription: "The semantic version is invalid."
            )
        }
        self = parsed
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

public enum RecipePackTrustPolicy: String, Codable, CaseIterable, Hashable, Sendable {
    case bundledApplicationSeal
    case pinnedPublisherKey
}

public enum RecipePackSignatureAlgorithm: String, Codable, CaseIterable, Hashable, Sendable {
    case applicationBundleSeal
    case ed25519
}

public struct RecipePackVersionReference: Codable, Hashable, Sendable {
    public var packID: String
    public var version: SemanticVersion

    public init(packID: String, version: SemanticVersion) {
        self.packID = packID
        self.version = version
    }
}

public struct RecipePackSupportAsset: Codable, Hashable, Sendable {
    public var relativePath: ManagedRelativePath
    public var byteCount: Int64
    public var sha256: String

    public init(relativePath: ManagedRelativePath, byteCount: Int64, sha256: String) {
        self.relativePath = relativePath
        self.byteCount = byteCount
        self.sha256 = sha256
    }
}

public struct RecipePackFixture: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var inspection: ISOInspection
    public var expectedRecipeID: String
    public var expectedReadiness: RecipeReadinessTier

    public init(
        id: String,
        inspection: ISOInspection,
        expectedRecipeID: String,
        expectedReadiness: RecipeReadinessTier
    ) {
        self.id = id
        self.inspection = inspection
        self.expectedRecipeID = expectedRecipeID
        self.expectedReadiness = expectedReadiness
    }
}

public struct RecipePackManifest: Codable, Hashable, Sendable {
    public static let currentSchemaVersion = 1
    public static let currentRecipeAPIVersion = 1

    public var schemaVersion: Int
    public var packID: String
    public var version: SemanticVersion
    public var createdAt: Date
    public var provenance: String
    public var publisherID: String
    public var minimumAppVersion: SemanticVersion
    public var maximumAppVersion: SemanticVersion?
    public var minimumRecipeAPIVersion: Int
    public var maximumRecipeAPIVersion: Int
    public var trustPolicy: RecipePackTrustPolicy
    public var releaseNotes: String
    public var supersedes: RecipePackVersionReference?
    public var recipes: [BootRecipe]
    public var supportAssets: [RecipePackSupportAsset]
    public var fixtures: [RecipePackFixture]

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        packID: String,
        version: SemanticVersion,
        createdAt: Date,
        provenance: String,
        publisherID: String,
        minimumAppVersion: SemanticVersion,
        maximumAppVersion: SemanticVersion? = nil,
        minimumRecipeAPIVersion: Int = Self.currentRecipeAPIVersion,
        maximumRecipeAPIVersion: Int = Self.currentRecipeAPIVersion,
        trustPolicy: RecipePackTrustPolicy,
        releaseNotes: String,
        supersedes: RecipePackVersionReference? = nil,
        recipes: [BootRecipe],
        supportAssets: [RecipePackSupportAsset] = [],
        fixtures: [RecipePackFixture]
    ) {
        self.schemaVersion = schemaVersion
        self.packID = packID
        self.version = version
        self.createdAt = createdAt
        self.provenance = provenance
        self.publisherID = publisherID
        self.minimumAppVersion = minimumAppVersion
        self.maximumAppVersion = maximumAppVersion
        self.minimumRecipeAPIVersion = minimumRecipeAPIVersion
        self.maximumRecipeAPIVersion = maximumRecipeAPIVersion
        self.trustPolicy = trustPolicy
        self.releaseNotes = releaseNotes
        self.supersedes = supersedes
        self.recipes = recipes
        self.supportAssets = supportAssets
        self.fixtures = fixtures
    }
}

public struct RecipePackEmbeddedAsset: Codable, Hashable, Sendable {
    public var relativePath: ManagedRelativePath
    public var data: Data

    public init(relativePath: ManagedRelativePath, data: Data) {
        self.relativePath = relativePath
        self.data = data
    }
}

public struct RecipePackArchive: Codable, Hashable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var canonicalManifest: Data
    public var manifestSHA256: String
    public var signatureAlgorithm: RecipePackSignatureAlgorithm
    public var keyID: String
    public var signature: Data
    public var assets: [RecipePackEmbeddedAsset]

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        canonicalManifest: Data,
        manifestSHA256: String,
        signatureAlgorithm: RecipePackSignatureAlgorithm,
        keyID: String,
        signature: Data,
        assets: [RecipePackEmbeddedAsset] = []
    ) {
        self.schemaVersion = schemaVersion
        self.canonicalManifest = canonicalManifest
        self.manifestSHA256 = manifestSHA256
        self.signatureAlgorithm = signatureAlgorithm
        self.keyID = keyID
        self.signature = signature
        self.assets = assets
    }

    public static func bundled(_ manifest: RecipePackManifest) throws -> Self {
        let data = try RecipePackCanonicalizer.encode(manifest)
        let assets = try manifest.supportAssets.map { descriptor in
            guard let assetData = RecipePackManifest.bundledSupportAssetData(for: descriptor.relativePath) else {
                throw RecipePackError.supportAssetInvalid(descriptor.relativePath.rawValue)
            }
            return RecipePackEmbeddedAsset(relativePath: descriptor.relativePath, data: assetData)
        }
        return Self(
            canonicalManifest: data,
            manifestSHA256: RecipePackVerifier.sha256(data),
            signatureAlgorithm: .applicationBundleSeal,
            keyID: "application-bundle",
            signature: Data(),
            assets: assets
        )
    }
}

public struct RecipePackVerificationKey: Hashable, Sendable {
    public var publisherID: String
    public var keyID: String
    public var rawRepresentation: Data

    public init(publisherID: String, keyID: String, rawRepresentation: Data) {
        self.publisherID = publisherID
        self.keyID = keyID
        self.rawRepresentation = rawRepresentation
    }
}

public struct RecipePackTrustStore: Sendable {
    public var keys: [RecipePackVerificationKey]

    public init(keys: [RecipePackVerificationKey] = []) {
        self.keys = keys
    }

    public func key(publisherID: String, keyID: String) -> RecipePackVerificationKey? {
        keys.first { $0.publisherID == publisherID && $0.keyID == keyID }
    }
}

public struct RecipePackVerificationContext: Sendable {
    public var appVersion: SemanticVersion
    public var recipeAPIVersion: Int
    public var bundledManifestDigests: [String: String]

    public init(
        appVersion: SemanticVersion,
        recipeAPIVersion: Int = RecipePackManifest.currentRecipeAPIVersion,
        bundledManifestDigests: [String: String] = [:]
    ) {
        self.appVersion = appVersion
        self.recipeAPIVersion = recipeAPIVersion
        self.bundledManifestDigests = bundledManifestDigests
    }
}

public struct VerifiedRecipePack: Hashable, Sendable {
    public var manifest: RecipePackManifest
    public var canonicalManifest: Data
    public var manifestSHA256: String
    public var signatureAlgorithm: RecipePackSignatureAlgorithm
    public var keyID: String
    public var signature: Data
    public var assets: [RecipePackEmbeddedAsset]

    public init(
        manifest: RecipePackManifest,
        canonicalManifest: Data,
        manifestSHA256: String,
        signatureAlgorithm: RecipePackSignatureAlgorithm,
        keyID: String,
        signature: Data,
        assets: [RecipePackEmbeddedAsset]
    ) {
        self.manifest = manifest
        self.canonicalManifest = canonicalManifest
        self.manifestSHA256 = manifestSHA256
        self.signatureAlgorithm = signatureAlgorithm
        self.keyID = keyID
        self.signature = signature
        self.assets = assets
    }
}

public enum RecipePackLifecycleState: String, Codable, CaseIterable, Hashable, Sendable {
    case installed
    case previous
    case active
}

public struct RecipePackRecord: Codable, Hashable, Sendable, Identifiable {
    public var packID: String
    public var version: SemanticVersion
    public var manifestSHA256: String
    public var publisherID: String
    public var provenance: String
    public var trustPolicy: RecipePackTrustPolicy
    public var signatureAlgorithm: RecipePackSignatureAlgorithm
    public var keyID: String
    public var state: RecipePackLifecycleState
    public var recipeCount: Int
    public var supportAssetCount: Int
    public var supportAssetBytes: Int64
    public var releaseNotes: String
    public var installedAt: Date
    public var activatedAt: Date?

    public var id: String { "\(packID)@\(version.description)" }

    public init(
        packID: String,
        version: SemanticVersion,
        manifestSHA256: String,
        publisherID: String,
        provenance: String,
        trustPolicy: RecipePackTrustPolicy,
        signatureAlgorithm: RecipePackSignatureAlgorithm,
        keyID: String,
        state: RecipePackLifecycleState,
        recipeCount: Int,
        supportAssetCount: Int,
        supportAssetBytes: Int64,
        releaseNotes: String,
        installedAt: Date,
        activatedAt: Date? = nil
    ) {
        self.packID = packID
        self.version = version
        self.manifestSHA256 = manifestSHA256
        self.publisherID = publisherID
        self.provenance = provenance
        self.trustPolicy = trustPolicy
        self.signatureAlgorithm = signatureAlgorithm
        self.keyID = keyID
        self.state = state
        self.recipeCount = recipeCount
        self.supportAssetCount = supportAssetCount
        self.supportAssetBytes = supportAssetBytes
        self.releaseNotes = releaseNotes
        self.installedAt = installedAt
        self.activatedAt = activatedAt
    }
}

public struct RecipePackListingRequest: Codable, Hashable, Sendable {
    public init() {}
}

public struct RecipePackListing: Codable, Hashable, Sendable {
    public var revision: UInt64
    public var records: [RecipePackRecord]

    public init(revision: UInt64 = 0, records: [RecipePackRecord] = []) {
        self.revision = revision
        self.records = records
    }

    public var active: RecipePackRecord? { records.first { $0.state == .active } }
    public var previous: RecipePackRecord? { records.first { $0.state == .previous } }
}

public struct RecipePackInstallRequest: Codable, Hashable, Sendable {
    public var archive: RecipePackArchive
    public var activateAfterInstall: Bool
    public var expectedRevision: UInt64

    public init(archive: RecipePackArchive, activateAfterInstall: Bool = true, expectedRevision: UInt64) {
        self.archive = archive
        self.activateAfterInstall = activateAfterInstall
        self.expectedRevision = expectedRevision
    }
}

public struct RecipePackActivationRequest: Codable, Hashable, Sendable {
    public var packID: String
    public var version: SemanticVersion
    public var expectedRevision: UInt64

    public init(packID: String, version: SemanticVersion, expectedRevision: UInt64) {
        self.packID = packID
        self.version = version
        self.expectedRevision = expectedRevision
    }
}

public struct RecipePackRollbackRequest: Codable, Hashable, Sendable {
    public var expectedRevision: UInt64

    public init(expectedRevision: UInt64) {
        self.expectedRevision = expectedRevision
    }
}

public struct RecipePackRemovalRequest: Codable, Hashable, Sendable {
    public var packID: String
    public var version: SemanticVersion
    public var expectedRevision: UInt64

    public init(packID: String, version: SemanticVersion, expectedRevision: UInt64) {
        self.packID = packID
        self.version = version
        self.expectedRevision = expectedRevision
    }
}

public struct RecipePackMutationResult: Codable, Hashable, Sendable {
    public var commandID: UUID
    public var listing: RecipePackListing
    public var demotedImageIDs: [UUID]

    public init(commandID: UUID, listing: RecipePackListing, demotedImageIDs: [UUID] = []) {
        self.commandID = commandID
        self.listing = listing
        self.demotedImageIDs = demotedImageIDs
    }
}

public enum RecipePackError: Error, Equatable, Sendable, CustomStringConvertible {
    case unsupportedArchiveSchema(Int)
    case archiveTooLarge
    case digestMismatch
    case manifestNotCanonical
    case manifestInvalid(String)
    case incompatibleApplication
    case incompatibleRecipeAPI
    case untrustedKey(String)
    case signatureInvalid
    case supportAssetInvalid(String)
    case fixtureFailed(String)

    public var description: String {
        switch self {
        case .unsupportedArchiveSchema(let version): "Unsupported recipe-pack archive schema \(version)."
        case .archiveTooLarge: "The recipe pack exceeds its bounded size or entry count."
        case .digestMismatch: "The recipe-pack manifest digest does not match its canonical bytes."
        case .manifestNotCanonical: "The recipe-pack manifest is not in the canonical wire format."
        case .manifestInvalid(let reason): "The recipe-pack manifest is invalid: \(reason)"
        case .incompatibleApplication: "The recipe pack is incompatible with this IPXease version."
        case .incompatibleRecipeAPI: "The recipe pack is incompatible with this recipe API version."
        case .untrustedKey(let keyID): "Recipe-pack signing key \(keyID) is not pinned for this publisher."
        case .signatureInvalid: "The recipe-pack signature is invalid."
        case .supportAssetInvalid(let path): "Recipe-pack support asset \(path) is invalid."
        case .fixtureFailed(let fixtureID): "Recipe-pack fixture \(fixtureID) did not match its declared result."
        }
    }
}

public extension RecipePackInstallRequest {
    func validate() throws {
        guard expectedRevision <= UInt64(Int64.max),
              archive.canonicalManifest.count <= RecipePackVerifier.maximumManifestBytes,
              archive.assets.count <= RecipePackVerifier.maximumAssetCount else {
            throw RecipePackError.archiveTooLarge
        }
        var total = 0
        for asset in archive.assets {
            let (next, overflow) = total.addingReportingOverflow(asset.data.count)
            guard !overflow, Int64(next) <= RecipePackVerifier.maximumTotalAssetBytes else {
                throw RecipePackError.archiveTooLarge
            }
            total = next
        }
    }
}

public extension RecipePackActivationRequest {
    func validate() throws {
        guard expectedRevision <= UInt64(Int64.max),
              !packID.isEmpty,
              packID.utf8.count <= 255 else {
            throw RecipePackError.manifestInvalid("The activation target is invalid.")
        }
    }
}

public extension RecipePackRollbackRequest {
    func validate() throws {
        guard expectedRevision <= UInt64(Int64.max) else {
            throw RecipePackError.manifestInvalid("The rollback revision is invalid.")
        }
    }
}

public extension RecipePackRemovalRequest {
    func validate() throws {
        guard expectedRevision <= UInt64(Int64.max),
              !packID.isEmpty,
              packID.utf8.count <= 255 else {
            throw RecipePackError.manifestInvalid("The removal target is invalid.")
        }
    }
}

public extension RecipePackListing {
    func validate() throws {
        guard revision <= UInt64(Int64.max), records.count <= 1_024,
              records.filter({ $0.state == .active }).count <= 1,
              records.filter({ $0.state == .previous }).count <= 1,
              Set(records.map(\.id)).count == records.count else {
            throw RecipePackError.manifestInvalid("The recipe-pack listing is inconsistent.")
        }
    }
}

public extension RecipePackMutationResult {
    func validate(commandID expectedCommandID: UUID? = nil) throws {
        if let expectedCommandID, commandID != expectedCommandID {
            throw RecipePackError.manifestInvalid("The recipe-pack command identity is inconsistent.")
        }
        try listing.validate()
        guard Set(demotedImageIDs).count == demotedImageIDs.count else {
            throw RecipePackError.manifestInvalid("The recipe-pack result repeats an image outcome.")
        }
    }
}

public enum RecipePackCanonicalizer {
    public static func encode(_ manifest: RecipePackManifest) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(manifest)
    }

    public static func decode(_ data: Data) throws -> RecipePackManifest {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(RecipePackManifest.self, from: data)
    }
}

public enum RecipePackVerifier {
    public static let maximumManifestBytes = 1 * 1_024 * 1_024
    public static let maximumAssetCount = 256
    public static let maximumAssetBytes: Int64 = 16 * 1_024 * 1_024
    public static let maximumTotalAssetBytes: Int64 = 64 * 1_024 * 1_024

    public static func verify(
        _ archive: RecipePackArchive,
        trustStore: RecipePackTrustStore,
        context: RecipePackVerificationContext
    ) throws -> VerifiedRecipePack {
        guard archive.schemaVersion == RecipePackArchive.currentSchemaVersion else {
            throw RecipePackError.unsupportedArchiveSchema(archive.schemaVersion)
        }
        guard !archive.canonicalManifest.isEmpty,
              archive.canonicalManifest.count <= maximumManifestBytes,
              archive.assets.count <= maximumAssetCount else { throw RecipePackError.archiveTooLarge }
        let computedDigest = sha256(archive.canonicalManifest)
        guard computedDigest == archive.manifestSHA256 else { throw RecipePackError.digestMismatch }

        let manifest: RecipePackManifest
        do {
            manifest = try RecipePackCanonicalizer.decode(archive.canonicalManifest)
            guard try RecipePackCanonicalizer.encode(manifest) == archive.canonicalManifest else {
                throw RecipePackError.manifestNotCanonical
            }
        } catch let error as RecipePackError {
            throw error
        } catch {
            throw RecipePackError.manifestInvalid("The canonical JSON could not be decoded: \(error)")
        }
        try validate(manifest, context: context)
        try verifyTrust(
            archive: archive,
            manifest: manifest,
            trustStore: trustStore,
            context: context
        )
        try verifyAssets(archive.assets, descriptors: manifest.supportAssets)
        try verifyFixtures(manifest.fixtures, recipes: manifest.recipes)
        return VerifiedRecipePack(
            manifest: manifest,
            canonicalManifest: archive.canonicalManifest,
            manifestSHA256: archive.manifestSHA256,
            signatureAlgorithm: archive.signatureAlgorithm,
            keyID: archive.keyID,
            signature: archive.signature,
            assets: archive.assets
        )
    }

    /// Declarative lint only: this returns no trusted capability. Signature and
    /// publisher approval still belong to verify(_:trustStore:context:).
    public static func lintContents(
        _ manifest: RecipePackManifest,
        assets: [RecipePackEmbeddedAsset],
        context: RecipePackVerificationContext
    ) throws {
        guard try RecipePackCanonicalizer.encode(manifest).count <= maximumManifestBytes,
              assets.count <= maximumAssetCount else { throw RecipePackError.archiveTooLarge }
        try validate(manifest, context: context)
        try verifyAssets(assets, descriptors: manifest.supportAssets)
        try verifyFixtures(manifest.fixtures, recipes: manifest.recipes)
    }

    public static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func validate(
        _ manifest: RecipePackManifest,
        context: RecipePackVerificationContext
    ) throws {
        guard manifest.schemaVersion == RecipePackManifest.currentSchemaVersion else {
            throw RecipePackError.manifestInvalid("Unsupported manifest schema \(manifest.schemaVersion).")
        }
        guard validIdentifier(manifest.packID, maximumBytes: 255),
              validIdentifier(manifest.publisherID, maximumBytes: 255),
              !manifest.provenance.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              manifest.provenance.utf8.count <= 2_048,
              !manifest.releaseNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              manifest.releaseNotes.utf8.count <= 16_384,
              manifest.createdAt.timeIntervalSince1970.isFinite,
              manifest.createdAt.timeIntervalSince1970 >= 0 else {
            throw RecipePackError.manifestInvalid("Pack identity, provenance, release notes, or date is invalid.")
        }
        guard context.appVersion >= manifest.minimumAppVersion,
              manifest.maximumAppVersion.map({ context.appVersion <= $0 }) ?? true else {
            throw RecipePackError.incompatibleApplication
        }
        guard manifest.minimumRecipeAPIVersion >= 1,
              manifest.minimumRecipeAPIVersion <= manifest.maximumRecipeAPIVersion,
              (manifest.minimumRecipeAPIVersion...manifest.maximumRecipeAPIVersion).contains(context.recipeAPIVersion) else {
            throw RecipePackError.incompatibleRecipeAPI
        }
        if let supersedes = manifest.supersedes {
            guard supersedes.packID == manifest.packID, supersedes.version < manifest.version else {
                throw RecipePackError.manifestInvalid("A superseded pack must be an older version of the same pack.")
            }
        }
        do {
            try RecipeManifestParser.validate(.init(recipes: manifest.recipes))
        } catch {
            throw RecipePackError.manifestInvalid(String(describing: error))
        }
        guard !manifest.recipes.isEmpty, manifest.recipes.count <= 512 else {
            throw RecipePackError.manifestInvalid("A pack must contain between 1 and 512 recipes.")
        }
        let fixtureIDs = Set(manifest.fixtures.map(\.id))
        guard fixtureIDs.count == manifest.fixtures.count, manifest.fixtures.count <= 2_048 else {
            throw RecipePackError.manifestInvalid("Fixture identifiers must be unique and bounded.")
        }
        for recipe in manifest.recipes {
            try validate(recipe, fixtureIDs: fixtureIDs)
        }
        let assetPaths = manifest.supportAssets.map(\.relativePath)
        guard Set(assetPaths).count == assetPaths.count else {
            throw RecipePackError.manifestInvalid("Support-asset paths must be unique.")
        }
    }

    private static func validate(_ recipe: BootRecipe, fixtureIDs: Set<String>) throws {
        guard validIdentifier(recipe.id, maximumBytes: 255),
              !recipe.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              recipe.displayName.utf8.count <= 255,
              !recipe.architectures.isEmpty,
              Set(recipe.architectures).count == recipe.architectures.count,
              !recipe.architectures.contains(.unknown),
              !recipe.supportedFirmware.isEmpty,
              Set(recipe.supportedFirmware).count == recipe.supportedFirmware.count,
              recipe.kernelArguments.count <= 64,
              recipe.kernelArguments.allSatisfy({ validArgument($0) }),
              (1...64).contains(recipe.extractionPolicy.maximumAssetCount),
              (1...Int64(8 * 1_024 * 1_024 * 1_024)).contains(recipe.extractionPolicy.maximumTotalBytes),
              recipe.fixtureIDs.count == Set(recipe.fixtureIDs).count,
              recipe.fixtureIDs.allSatisfy(fixtureIDs.contains),
              recipe.limitations.count <= 64,
              recipe.limitations.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 1_024 }),
              (-10_000...10_000).contains(recipe.priority) else {
            throw RecipePackError.manifestInvalid("Recipe \(recipe.id) has invalid bounds or typed fields.")
        }
        switch recipe.installationSourceStrategy {
        case .generationHTTPISO:
            guard let name = recipe.sourceArgumentName, validArgumentName(name) else {
                throw RecipePackError.manifestInvalid("Recipe \(recipe.id) requires a safe source argument name.")
            }
        case .installerNetwork, .sessionReadOnlySMB, .incomplete:
            guard recipe.sourceArgumentName == nil else {
                throw RecipePackError.manifestInvalid("Recipe \(recipe.id) has an unused source argument name.")
            }
        }
        if recipe.readinessTier == .ready {
            guard recipe.installationSourceStrategy != .incomplete,
                  !recipe.fixtureIDs.isEmpty,
                  !recipe.validatedReleasePatterns.isEmpty,
                  recipe.validatedReleasePatterns.allSatisfy({ !$0.contains("*") && !$0.contains("?") }),
                  recipe.secureBootPolicy == .unsupported else {
                throw RecipePackError.manifestInvalid(
                    "Ready recipe \(recipe.id) requires exact releases, fixtures, a complete source, and no Secure Boot claim."
                )
            }
        } else if recipe.limitations.isEmpty {
            throw RecipePackError.manifestInvalid("Non-Ready recipe \(recipe.id) must explain its limitation.")
        }
    }

    private static func verifyTrust(
        archive: RecipePackArchive,
        manifest: RecipePackManifest,
        trustStore: RecipePackTrustStore,
        context: RecipePackVerificationContext
    ) throws {
        switch manifest.trustPolicy {
        case .bundledApplicationSeal:
            guard archive.signatureAlgorithm == .applicationBundleSeal,
                  archive.keyID == "application-bundle",
                  archive.signature.isEmpty,
                  context.bundledManifestDigests[manifest.packID] == archive.manifestSHA256 else {
                throw RecipePackError.signatureInvalid
            }
        case .pinnedPublisherKey:
            guard archive.signatureAlgorithm == .ed25519,
                  archive.signature.count == 64,
                  let key = trustStore.key(publisherID: manifest.publisherID, keyID: archive.keyID) else {
                throw RecipePackError.untrustedKey(archive.keyID)
            }
            let publicKey: Curve25519.Signing.PublicKey
            do {
                publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: key.rawRepresentation)
            } catch {
                throw RecipePackError.untrustedKey(archive.keyID)
            }
            guard publicKey.isValidSignature(archive.signature, for: archive.canonicalManifest) else {
                throw RecipePackError.signatureInvalid
            }
        }
    }

    private static func verifyAssets(
        _ assets: [RecipePackEmbeddedAsset],
        descriptors: [RecipePackSupportAsset]
    ) throws {
        guard assets.count == descriptors.count,
              Set(assets.map(\.relativePath)).count == assets.count else {
            throw RecipePackError.supportAssetInvalid("count or duplicate path")
        }
        let byPath = Dictionary(uniqueKeysWithValues: assets.map { ($0.relativePath, $0.data) })
        var total: Int64 = 0
        for descriptor in descriptors {
            guard descriptor.byteCount > 0,
                  descriptor.byteCount <= maximumAssetBytes,
                  descriptor.sha256.count == 64,
                  descriptor.sha256.allSatisfy({ $0.isHexDigit && !$0.isUppercase }),
                  let data = byPath[descriptor.relativePath],
                  data.count == descriptor.byteCount,
                  sha256(data) == descriptor.sha256 else {
                throw RecipePackError.supportAssetInvalid(descriptor.relativePath.rawValue)
            }
            let (next, overflow) = total.addingReportingOverflow(descriptor.byteCount)
            guard !overflow, next <= maximumTotalAssetBytes else { throw RecipePackError.archiveTooLarge }
            total = next
        }
    }

    private static func verifyFixtures(_ fixtures: [RecipePackFixture], recipes: [BootRecipe]) throws {
        let manifest = BootRecipeManifest(recipes: recipes)
        for fixture in fixtures {
            guard validIdentifier(fixture.id, maximumBytes: 255),
                  fixture.inspection.relativePaths.count <= 100_000,
                  fixture.inspection.metadata.count <= 256,
                  let match = RecipeMatcher.bestMatch(in: manifest, inspection: fixture.inspection),
                  match.recipe.id == fixture.expectedRecipeID,
                  match.recipe.readinessTier == fixture.expectedReadiness else {
                throw RecipePackError.fixtureFailed(fixture.id)
            }
            if fixture.expectedReadiness == .ready {
                guard let release = fixture.inspection.release,
                      match.recipe.validatedReleasePatterns.contains(release) else {
                    throw RecipePackError.fixtureFailed(fixture.id)
                }
            }
        }
    }

    private static func validIdentifier(_ value: String, maximumBytes: Int) -> Bool {
        !value.isEmpty && value != "." && value != ".." && value.utf8.count <= maximumBytes && value.utf8.allSatisfy {
            (48...57).contains($0) ||
            (65...90).contains($0) ||
            (97...122).contains($0) ||
            $0 == 46 || $0 == 45 || $0 == 95
        }
    }

    private static func validArgument(_ value: String) -> Bool {
        value.utf8.count <= 512 && IPXEScriptRenderer.isSafeKernelArgument(value)
    }

    private static func validArgumentName(_ value: String) -> Bool {
        validIdentifier(value, maximumBytes: 64) && !value.contains(".")
    }
}

public extension RecipePackManifest {
    /// The bundled Ubuntu NoCloud user-data is deliberately credential-free:
    /// identity creates the first-boot local account with a locked password,
    /// while SSH password and root access remain disabled. The disposable
    /// qualification VM is the only supported target for the direct layout.
    static let builtInUbuntuAutoinstallAssetPath = try! ManagedRelativePath(
        "automation/ubuntu/autoinstall.user-data"
    )

    static let builtInUbuntuAutoinstallAssetData: Data = {
        let lines = [
            "#cloud-config",
            "autoinstall:",
            "  version: 1",
            "  refresh-installer:",
            "    update: false",
            "  locale: en_US.UTF-8",
            "  keyboard:",
            "    layout: us",
            "  timezone: UTC",
            "  storage:",
            "    layout:",
            "      name: direct",
            "  identity:",
            "    hostname: ubuntu-pxe",
            "    username: ubuntu",
            "    password: \"!\"",
            "    realname: Ubuntu User",
            "  ssh:",
            "    install-server: false",
            "    allow-pw: false",
            "  shutdown: reboot",
            "  late-commands:",
            "    - \"echo 'PXE_INSTALL_SUCCESS' > /target/etc/pxease-installed\"",
            "    - \"if mountpoint -q /target/boot/efi; then echo 'PXE_INSTALL_SUCCESS' > /target/boot/efi/pxease-installed; fi\"",
            "  user-data:",
            "    disable_root: true",
            "    runcmd:",
            "      - [ sh, -c, \"echo 'PXE_FIRST_BOOT_SUCCESS' > /etc/pxease-first-boot\" ]",
            "      - [ sh, -c, \"if mountpoint -q /boot/efi; then echo 'PXE_FIRST_BOOT_SUCCESS' > /boot/efi/pxease-first-boot; fi\" ]",
        ]
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }()

    /// A hash-bound Windows answer-file template for the unattended
    /// qualification lane. The profile editor serializes the selected
    /// profile options into the private seed used by a local transaction;
    /// this immutable pack asset supplies the matching declarative recipe
    /// identity. It contains no SMB credential and does not unlock Q2
    /// publication by itself.
    static let builtInWindowsUnattendQualificationAssetPath = try! ManagedRelativePath(
        "automation/windows/unattend-qualification.xml"
    )

    static let builtInWindowsUnattendQualificationAssetData: Data = {
        let lines = [
            "<?xml version=\"1.0\" encoding=\"utf-8\"?>",
            "<!-- PXEase Windows unattended qualification template; profile-bound seed generation supplies the selected options; no SMB credential. -->",
            "<unattend xmlns=\"urn:schemas-microsoft-com:unattend\" xmlns:wcm=\"http://schemas.microsoft.com/WMIConfig/2002/State\">",
            "  <settings pass=\"windowsPE\">",
            "    <component name=\"Microsoft-Windows-Setup\" processorArchitecture=\"amd64\" publicKeyToken=\"31bf3856ad364e35\" language=\"neutral\" versionScope=\"nonSxS\">",
            "      <RunSynchronous>",
            "        <RunSynchronousCommand wcm:action=\"add\"><Order>1</Order><Path>reg add HKLM\\SYSTEM\\Setup\\LabConfig /v BypassTPMCheck /t REG_DWORD /d 1 /f</Path></RunSynchronousCommand>",
            "        <RunSynchronousCommand wcm:action=\"add\"><Order>2</Order><Path>reg add HKLM\\SYSTEM\\Setup\\LabConfig /v BypassSecureBootCheck /t REG_DWORD /d 1 /f</Path></RunSynchronousCommand>",
            "        <RunSynchronousCommand wcm:action=\"add\"><Order>3</Order><Path>reg add HKLM\\SYSTEM\\Setup\\LabConfig /v BypassRAMCheck /t REG_DWORD /d 1 /f</Path></RunSynchronousCommand>",
            "        <RunSynchronousCommand wcm:action=\"add\"><Order>4</Order><Path>reg add HKLM\\SYSTEM\\Setup\\LabConfig /v BypassCPUCheck /t REG_DWORD /d 1 /f</Path></RunSynchronousCommand>",
            "        <RunSynchronousCommand wcm:action=\"add\"><Order>5</Order><Path>reg add HKLM\\SYSTEM\\Setup\\LabConfig /v BypassStorageCheck /t REG_DWORD /d 1 /f</Path></RunSynchronousCommand>",
            "            </RunSynchronous>",
            "    </component>",
            "  </settings>",
            "  <settings pass=\"oobeSystem\">",
            "    <component name=\"Microsoft-Windows-Shell-Setup\" processorArchitecture=\"amd64\" publicKeyToken=\"31bf3856ad364e35\" language=\"neutral\" versionScope=\"nonSxS\">",
            "      <OOBE><HideEULAPage>true</HideEULAPage><HideOnlineAccountScreens>true</HideOnlineAccountScreens><HideWirelessSetupInOOBE>true</HideWirelessSetupInOOBE><ProtectYourPC>3</ProtectYourPC></OOBE>",
            "      <UserAccounts><LocalAccounts><LocalAccount wcm:action=\"add\"><Name>Admin</Name><Group>Administrators</Group><DisplayName>Administrator</DisplayName><Password><Value></Value><PlainText>true</PlainText></Password></LocalAccount></LocalAccounts></UserAccounts>",
            "      <FirstLogonCommands><SynchronousCommand wcm:action=\"add\"><Order>1</Order><CommandLine>cmd /c echo PXE_WINDOWS_UNATTENDED_COMPLETE ^> C:\\pxease-windows-unattended.txt</CommandLine></SynchronousCommand></FirstLogonCommands>",
            "    </component>",
            "  </settings>",
            "</unattend>",
        ]
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }()

    static func bundledSupportAssetData(for path: ManagedRelativePath) -> Data? {
        switch path {
        case builtInUbuntuAutoinstallAssetPath:
            builtInUbuntuAutoinstallAssetData
        case builtInWindowsUnattendQualificationAssetPath:
            builtInWindowsUnattendQualificationAssetData
        default:
            nil
        }
    }

    /// Returns the non-secret, hash-bound reference used by the supported
    /// Ubuntu unattended adapter. The account credential remains inside the
    /// signed support asset and is never copied into profile metadata.
    static func builtInUbuntuAutomatedInstallReference() throws -> AutomatedInstallConfigurationReference {
        let archive = try RecipePackArchive.bundled(.builtInCore)
        guard let bundleAsset = builtInCore.supportAssets.first(where: {
            $0.relativePath == builtInUbuntuAutoinstallAssetPath
        }) else {
            throw RecipePackError.supportAssetInvalid(builtInUbuntuAutoinstallAssetPath.rawValue)
        }
        return AutomatedInstallConfigurationReference(
            adapter: .ubuntuAutoinstall,
            recipePack: RecipePackVersionReference(
                packID: builtInCore.packID,
                version: builtInCore.version
            ),
            recipePackManifestSHA256: archive.manifestSHA256,
            bundleAsset: bundleAsset
        )
    }

    /// Returns the Windows unattended qualification reference. The adapter
    /// remains publication-gated until the full Windows Q2 route is
    /// qualified, but the exact profile can be prepared and exercised by the
    /// bounded local transaction runner.
    static func builtInWindowsUnattendedQualificationReference() throws -> AutomatedInstallConfigurationReference {
        let archive = try RecipePackArchive.bundled(.builtInCore)
        guard let bundleAsset = builtInCore.supportAssets.first(where: {
            $0.relativePath == builtInWindowsUnattendQualificationAssetPath
        }) else {
            throw RecipePackError.supportAssetInvalid(builtInWindowsUnattendQualificationAssetPath.rawValue)
        }
        return AutomatedInstallConfigurationReference(
            adapter: .windowsUnattend,
            recipePack: RecipePackVersionReference(
                packID: builtInCore.packID,
                version: builtInCore.version
            ),
            recipePackManifestSHA256: archive.manifestSHA256,
            bundleAsset: bundleAsset
        )
    }

    /// Maps verified import output to a bundled, hash-bound automation route.
    /// Windows uses one schema-valid profile-bound answer-file adapter for
    /// every imported Windows image; the image-specific source and edition
    /// remain bound by the imported media record and are not guessed from a
    /// product key. Linux keeps its exact recipe identity requirement.
    static func builtInAutomatedInstallReference(
        for family: OperatingSystemFamily,
        recipeID: String?
    ) throws -> AutomatedInstallConfigurationReference? {
        switch (family, recipeID) {
        case (.ubuntu, "org.pxestudio.ubuntu.lts"):
            try builtInUbuntuAutomatedInstallReference()
        case (.windows, _):
            try builtInWindowsUnattendedQualificationReference()
        default:
            nil
        }
    }

    /// The retained predecessor is used only to advance a supported 1.2.0
    /// catalog through its exact migration chain. Its canonical digest remains
    /// pinned to the previous manifest; future recipe changes must not silently
    /// rewrite that predecessor's immutable identity.
    static let builtInCoreV13ManifestSHA256 = "8a340963d929f8422546b71d537b8948cb488a7cec2cad68fae3ff7a239d4d36"

    static let builtInCoreV13: RecipePackManifest = {
        var previous = builtInCore
        previous.version = SemanticVersion("1.3.0")!
        previous.createdAt = Date(timeIntervalSince1970: 1_785_283_200)
        previous.releaseNotes = "Exact Ubuntu 24.04.4 and Windows 11 LTSC 2024 workflows, hash-bound Ubuntu and Windows unattended assets, and explicit detection-only Linux and derivative recipes."
        previous.supersedes = RecipePackVersionReference(
            packID: previous.packID, version: SemanticVersion("1.2.0")!
        )
        previous.recipes.removeAll { $0.id == BootRecipeManifest.inspectedWindowsRecipeID }
        previous.fixtures.removeAll { $0.expectedRecipeID == BootRecipeManifest.inspectedWindowsRecipeID }
        return previous
    }()

    static let builtInCore: RecipePackManifest = {
        let fixtures: [RecipePackFixture] = [
            .init(
                id: "windows11-ltsc2024-26100.1742-amd64",
                inspection: try! .init(
                    volumeLabel: "Windows 11 IoT Enterprise LTSC 2024",
                    architecture: .x86_64,
                    release: "26100.1742",
                    rawRelativePaths: ["boot/bcd", "boot/boot.sdi", "sources/boot.wim"]
                ),
                expectedRecipeID: "org.pxestudio.windows11.ltsc2024",
                expectedReadiness: .ready
            ),
            .init(
                id: "inspected-windows10-x64-wim-layout",
                inspection: try! .init(
                    volumeLabel: "Windows 10 Enterprise",
                    architecture: .x86_64,
                    release: "19045.0",
                    rawRelativePaths: ["boot/bcd", "boot/boot.sdi", "sources/boot.wim"],
                    metadata: [BootRecipeManifest.inspectedWindowsMetadataKey: BootRecipeManifest.inspectedWindowsMetadataValue]
                ),
                expectedRecipeID: BootRecipeManifest.inspectedWindowsRecipeID,
                expectedReadiness: .experimental
            ),
            .init(
                id: "inspected-windows11-x64-wim-layout",
                inspection: try! .init(
                    volumeLabel: "Windows 11 IoT Enterprise",
                    architecture: .x86_64,
                    release: "26300.9457",
                    rawRelativePaths: ["boot/bcd", "boot/boot.sdi", "sources/boot.wim"],
                    metadata: [BootRecipeManifest.inspectedWindowsMetadataKey: BootRecipeManifest.inspectedWindowsMetadataValue]
                ),
                expectedRecipeID: BootRecipeManifest.inspectedWindowsRecipeID,
                expectedReadiness: .experimental
            ),
            .init(
                id: "ubuntu-24.04.4-desktop-amd64",
                inspection: try! .init(
                    volumeLabel: "Ubuntu 24.04.4 LTS amd64",
                    architecture: .x86_64,
                    release: "24.04.4",
                    rawRelativePaths: ["casper/vmlinuz", "casper/initrd", "boot/grub/efi.img"]
                ),
                expectedRecipeID: "org.pxestudio.ubuntu.lts",
                expectedReadiness: .ready
            ),
            .init(
                id: "ubuntu-24.04.4-live-server-amd64",
                inspection: try! .init(
                    volumeLabel: "Ubuntu-Server 24.04.4 LTS amd64",
                    architecture: .x86_64,
                    release: "24.04.4",
                    rawRelativePaths: ["casper/vmlinuz", "casper/initrd"]
                ),
                expectedRecipeID: "org.pxestudio.ubuntu.lts",
                expectedReadiness: .ready
            ),
            .init(
                id: "debian-13-netinst-amd64",
                inspection: try! .init(
                    volumeLabel: "Debian 13 amd64",
                    architecture: .x86_64,
                    release: "13.0",
                    rawRelativePaths: ["install.amd/vmlinuz", "install.amd/initrd.gz", "isolinux/menu.cfg"]
                ),
                expectedRecipeID: "org.pxestudio.debian.stable",
                expectedReadiness: .actionRequired
            ),
            .init(
                id: "debian-13-live-amd64",
                inspection: try! .init(
                    volumeLabel: "Debian Live 13 amd64",
                    architecture: .x86_64,
                    release: "13.0",
                    rawRelativePaths: ["live/vmlinuz-6.12-amd64", "live/initrd.img-6.12-amd64", "boot/grub/grub.cfg"]
                ),
                expectedRecipeID: "org.pxestudio.debian.stable",
                expectedReadiness: .actionRequired
            ),
            .init(
                id: "fedora-44-workstation-x86_64",
                inspection: try! .init(
                    volumeLabel: "Fedora-WS-Live-44-1-2",
                    architecture: .x86_64,
                    release: "44",
                    rawRelativePaths: ["images/pxeboot/vmlinuz", "images/pxeboot/initrd.img"]
                ),
                expectedRecipeID: "org.pxestudio.fedora",
                expectedReadiness: .actionRequired
            ),
            .init(
                id: "fedora-44-server-x86_64",
                inspection: try! .init(
                    volumeLabel: "Fedora-Server-dvd-x86_64-44",
                    architecture: .x86_64,
                    release: "44",
                    rawRelativePaths: ["images/pxeboot/vmlinuz", "images/pxeboot/initrd.img"]
                ),
                expectedRecipeID: "org.pxestudio.fedora",
                expectedReadiness: .actionRequired
            ),
            .init(
                id: "arch-2026.08.01-x86_64",
                inspection: try! .init(
                    volumeLabel: "ARCH_202607",
                    architecture: .x86_64,
                    release: "2026.08.01",
                    rawRelativePaths: ["arch/boot/x86_64/vmlinuz-linux", "arch/boot/x86_64/initramfs-linux.img"]
                ),
                expectedRecipeID: "org.pxestudio.archlinux",
                expectedReadiness: .actionRequired
            ),
            derivativeFixture("bazzite-detection-x86_64", label: "Bazzite 43", recipe: "org.pxestudio.bazzite", fedora: true),
            derivativeFixture("cachyos-detection-x86_64", label: "CachyOS 2026.07", recipe: "org.pxestudio.cachyos", fedora: false),
            .init(
                id: "pop-os-detection-x86_64",
                inspection: try! .init(
                    volumeLabel: "Pop_OS 24.04 amd64",
                    architecture: .x86_64,
                    release: "24.04",
                    rawRelativePaths: ["casper/vmlinuz", "casper/initrd"]
                ),
                expectedRecipeID: "org.pxestudio.pop-os",
                expectedReadiness: .actionRequired
            ),
            derivativeFixture("nobara-detection-x86_64", label: "Nobara 42", recipe: "org.pxestudio.nobara", fedora: true),
        ]
        return RecipePackManifest(
            packID: "org.pxestudio.core",
            // Recipes and support assets share an immutable pack identity.
            // A recipe addition requires a new version even when every pinned
            // support asset and third-party payload remains byte-identical.
            version: SemanticVersion("1.4.0")!,
            createdAt: Date(timeIntervalSince1970: 1_790_985_600),
            provenance: "Bundled PXECore recipe manifest",
            publisherID: "org.pxestudio",
            minimumAppVersion: SemanticVersion("0.1.0")!,
            trustPolicy: .bundledApplicationSeal,
            releaseNotes: "Retains the exact Ubuntu 24.04.4 and Windows 11 LTSC 2024 workflows and unchanged hash-bound unattended assets. Adds an experimental generic Windows x64 layout for source-bound deterministic WIM inspection; prepared assets do not establish physical client qualification. Linux and derivative detection policies remain unchanged.",
            supersedes: RecipePackVersionReference(
                packID: "org.pxestudio.core",
                version: SemanticVersion("1.3.0")!
            ),
            recipes: BootRecipeManifest.builtIn.recipes,
            supportAssets: [
                .init(
                    relativePath: builtInUbuntuAutoinstallAssetPath,
                    byteCount: Int64(builtInUbuntuAutoinstallAssetData.count),
                    sha256: RecipePackVerifier.sha256(builtInUbuntuAutoinstallAssetData)
                ),
                .init(
                    relativePath: builtInWindowsUnattendQualificationAssetPath,
                    byteCount: Int64(builtInWindowsUnattendQualificationAssetData.count),
                    sha256: RecipePackVerifier.sha256(builtInWindowsUnattendQualificationAssetData)
                )
            ],
            fixtures: fixtures
        )
    }()

    private static func derivativeFixture(
        _ id: String,
        label: String,
        recipe: String,
        fedora: Bool
    ) -> RecipePackFixture {
        let paths = fedora
            ? ["images/pxeboot/vmlinuz", "images/pxeboot/initrd.img"]
            : ["arch/boot/x86_64/vmlinuz-linux", "arch/boot/x86_64/initramfs-linux.img"]
        return .init(
            id: id,
            inspection: try! .init(
                volumeLabel: label,
                architecture: .x86_64,
                rawRelativePaths: paths
            ),
            expectedRecipeID: recipe,
            expectedReadiness: .actionRequired
        )
    }
}
