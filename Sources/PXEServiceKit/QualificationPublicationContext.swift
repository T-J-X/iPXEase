import CryptoKit
import Darwin
import Foundation
import PXECore

/// The portion of the candidate identity that can be re-measured from the
/// installed application pair at publication time. Source, package, and
/// toolchain provenance remain part of the helper-accepted route; executable
/// hashes and build numbers prevent a later installed pair from silently
/// inheriting that route.
public struct QualificationRuntimeCandidateIdentity: Sendable, Equatable {
    public var appBuild: String
    public var helperBuild: String
    public var appSHA256: String
    public var helperSHA256: String

    public init(
        appBuild: String,
        helperBuild: String,
        appSHA256: String,
        helperSHA256: String
    ) {
        self.appBuild = appBuild
        self.helperBuild = helperBuild
        self.appSHA256 = appSHA256
        self.helperSHA256 = helperSHA256
    }

    /// Resolves the exact executable pair enclosing a production ThirdParty
    /// root. A source-tree or test-bundle path returns nil; a path that claims
    /// to be inside PXEase.app but has an incomplete pair fails closed.
    public static func resolve(thirdPartyRoot: URL?) throws -> Self? {
        guard let thirdPartyRoot else { return nil }
        let root = thirdPartyRoot.standardizedFileURL
        guard root.lastPathComponent == "ThirdParty",
              root.deletingLastPathComponent().lastPathComponent == "Resources",
              root.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent == "Contents" else {
            return nil
        }
        let appBundle = root
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        guard appBundle.pathExtension == "app" else { return nil }

        let infoURL = appBundle.appendingPathComponent("Contents/Info.plist")
        let infoData = try Data(contentsOf: infoURL, options: [.mappedIfSafe])
        guard let info = try PropertyListSerialization.propertyList(
            from: infoData,
            options: [],
            format: nil
        ) as? [String: Any],
              info["CFBundleIdentifier"] as? String == "dev.pxestudio.app",
              let executableName = info["CFBundleExecutable"] as? String,
              !executableName.isEmpty,
              let build = info["CFBundleVersion"] as? String,
              !build.isEmpty,
              build.utf8.count <= 64 else {
            throw ServiceError.invalidConfiguration(
                "The installed application cannot provide a bounded qualification candidate identity."
            )
        }
        let appExecutable = appBundle
            .appendingPathComponent("Contents/MacOS", isDirectory: true)
            .appendingPathComponent(executableName)
        let helperExecutable = appBundle
            .appendingPathComponent("Contents/Library/LaunchServices/PXEStudioDaemon")
        return Self(
            appBuild: build,
            helperBuild: build,
            appSHA256: try sha256(ofRegularFile: appExecutable),
            helperSHA256: try sha256(ofRegularFile: helperExecutable)
        )
    }

    private static func sha256(ofRegularFile url: URL) throws -> String {
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_nlink == 1,
              metadata.st_size > 0,
              metadata.st_size <= 512 * 1_024 * 1_024 else {
            throw ServiceError.invalidConfiguration(
                "An installed qualification executable is missing, linked, or outside its size bound."
            )
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1_048_576) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// Exact measured candidate/runtime identity supplied to normal publication.
/// Profile mode, answer bundle, revision, and profile digest are derived from
/// each immutable profile rather than copied from one global context.
public struct QualificationPublicationContext: Sendable, Equatable {
    public struct ProviderBinding: Sendable, Equatable {
        public var providerID: String
        public var manifestSHA256: String

        public init(providerID: String, manifestSHA256: String) {
            self.providerID = providerID
            self.manifestSHA256 = manifestSHA256
        }
    }

    public var providerBindingsByImageID: [UUID: ProviderBinding]
    public var recipeManifestSHA256: String
    public var appBuild: String
    public var helperBuild: String
    public var sourceCommit: String
    public var packageSHA256: String
    public var appSHA256: String
    public var helperSHA256: String
    public var toolchainSHA256: String
    public var machineIdentifier: String
    public var topologySHA256: String
    public var driverSetSHA256ByProfileID: [UUID: String]
    public var customRecipeSHA256ByProfileID: [UUID: String]

    public init(
        providerBindingsByImageID: [UUID: ProviderBinding] = [:],
        recipeManifestSHA256: String,
        appBuild: String,
        helperBuild: String,
        sourceCommit: String,
        packageSHA256: String,
        appSHA256: String,
        helperSHA256: String,
        toolchainSHA256: String,
        machineIdentifier: String,
        topologySHA256: String,
        driverSetSHA256ByProfileID: [UUID: String] = [:],
        customRecipeSHA256ByProfileID: [UUID: String] = [:]
    ) {
        self.providerBindingsByImageID = providerBindingsByImageID
        self.recipeManifestSHA256 = recipeManifestSHA256
        self.appBuild = appBuild
        self.helperBuild = helperBuild
        self.sourceCommit = sourceCommit
        self.packageSHA256 = packageSHA256
        self.appSHA256 = appSHA256
        self.helperSHA256 = helperSHA256
        self.toolchainSHA256 = toolchainSHA256
        self.machineIdentifier = machineIdentifier
        self.topologySHA256 = topologySHA256
        self.driverSetSHA256ByProfileID = driverSetSHA256ByProfileID
        self.customRecipeSHA256ByProfileID = customRecipeSHA256ByProfileID
    }

    /// Computes the exact normal-publication route. The publication generation
    /// is retained in the request but excluded from the route digest; campaign
    /// admission records the reviewed transition from capture generation(s) to
    /// this fresh generation.
    public func routeIdentity(
        for image: ManagedBootImage,
        profile: PXECore.BootProfile,
        firmware: PXECore.FirmwareMode,
        secureBoot: Bool,
        publicationGenerationID: UUID
    ) throws -> PXECore.QualificationRouteIdentity {
        try profile.validateForPersistence()
        guard profile.imageID == image.id,
              let imageSHA256 = image.sha256 else {
            throw ServiceError.invalidConfiguration(
                "A qualification publication route has a mismatched profile or unverified image."
            )
        }
        let profileSHA256 = try Self.profileSHA256(profile)
        let unattendedBundleSHA256: String?
        switch profile.installMode {
        case .manual:
            unattendedBundleSHA256 = nil
        case .automated:
            guard let bundleSHA256 = profile.automatedInstall?.bundleAsset.sha256 else {
                throw ServiceError.invalidConfiguration(
                    "An Automated qualification route is missing its exact answer bundle."
                )
            }
            unattendedBundleSHA256 = bundleSHA256
        }
        let provider = providerBindingsByImageID[image.id]
        let architecture: PXECore.MachineArchitecture = switch image.classification.architecture {
        case .x86_64: .x86_64
        case .arm64: .arm64
        case .unknown: .unknown
        }
        let dimensions = PXECore.QualificationEvidenceDimensions(
            imageFamily: image.classification.family.coreFamily,
            imageSHA256: imageSHA256,
            imageByteCount: image.byteCount,
            providerID: provider?.providerID,
            providerManifestSHA256: provider?.manifestSHA256,
            recipeID: image.classification.recipeID,
            recipeManifestSHA256: recipeManifestSHA256,
            appBuild: appBuild,
            helperBuild: helperBuild,
            sourceCommit: sourceCommit,
            packageSHA256: packageSHA256,
            appSHA256: appSHA256,
            helperSHA256: helperSHA256,
            toolchainSHA256: toolchainSHA256,
            profileID: profile.id,
            profileRevision: profile.revision,
            profileSHA256: profileSHA256,
            generationID: publicationGenerationID,
            firmware: firmware,
            secureBoot: secureBoot,
            machineIdentifier: machineIdentifier,
            topologySHA256: topologySHA256,
            clientArchitecture: architecture,
            installMode: profile.installMode,
            driverSetSHA256: driverSetSHA256ByProfileID[profile.id],
            unattendedBundleSHA256: unattendedBundleSHA256,
            customRecipeSHA256: customRecipeSHA256ByProfileID[profile.id]
        )
        try dimensions.validate()
        return dimensions.routeIdentity
    }

    public static func profileSHA256(_ profile: PXECore.BootProfile) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .millisecondsSince1970
        let data = try encoder.encode(profile)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Reconstructs a publication candidate from helper-accepted route
    /// authority when the runtime has re-measured the installed executable
    /// pair. This is the normal production composition path; it does not
    /// create authority, and the campaign policy still performs the final
    /// exact gate decision.
    public static func acceptedRouteIdentity(
        for image: ManagedBootImage,
        profile: PXECore.BootProfile,
        firmware: PXECore.FirmwareMode,
        secureBoot: Bool,
        activeRecipeManifestSHA256: String?,
        runtimeIdentity: QualificationRuntimeCandidateIdentity,
        records: [PXECore.QualificationEvidenceRecord],
        campaigns: [PXECore.QualificationCampaignRecord],
        now: Date = Date()
    ) throws -> PXECore.QualificationRouteIdentity? {
        try profile.validateForPersistence()
        guard profile.imageID == image.id,
              let imageSHA256 = image.sha256 else { return nil }
        let profileSHA256 = try Self.profileSHA256(profile)
        let family = image.classification.family.coreFamily
        let architecture: PXECore.MachineArchitecture = switch image.classification.architecture {
        case .x86_64: .x86_64
        case .arm64: .arm64
        case .unknown: .unknown
        }
        let unattendedBundleSHA256: String?
        switch profile.installMode {
        case .manual:
            unattendedBundleSHA256 = nil
        case .automated:
            guard let digest = profile.automatedInstall?.bundleAsset.sha256 else { return nil }
            unattendedBundleSHA256 = digest
        }

        var recordByID: [UUID: PXECore.QualificationEvidenceRecord] = [:]
        for record in records {
            guard recordByID.updateValue(record, forKey: record.id) == nil else { return nil }
        }
        var candidateIdentities = Set<PXECore.QualificationRouteIdentity>()
        for campaign in campaigns {
            guard campaign.status == .accepted,
                  campaign.expiresAt.map({ $0 > now }) ?? true,
                  (try? campaign.validate(now: now)) != nil else { continue }
            for recordID in campaign.evidenceRecordIDs {
                guard let record = recordByID[recordID],
                      record.schemaVersion == PXECore.QualificationEvidenceRecord.currentSchema,
                      record.status == .passed,
                      record.dimensions.campaignID == campaign.id,
                      record.revokedAt == nil,
                      record.expiresAt.map({ $0 > now }) ?? true,
                      (try? record.validate(now: now)) != nil else { continue }
                let identity = record.dimensions.routeIdentity
                guard identity.imageFamily == family,
                      identity.imageSHA256 == imageSHA256,
                      identity.imageByteCount == image.byteCount,
                      identity.recipeID == image.classification.recipeID,
                      identity.recipeManifestSHA256 == activeRecipeManifestSHA256,
                      identity.appBuild == runtimeIdentity.appBuild,
                      identity.helperBuild == runtimeIdentity.helperBuild,
                      identity.appSHA256 == runtimeIdentity.appSHA256,
                      identity.helperSHA256 == runtimeIdentity.helperSHA256,
                      identity.profileID == profile.id,
                      identity.profileRevision == profile.revision,
                      identity.profileSHA256 == profileSHA256,
                      identity.firmware == firmware,
                      identity.secureBoot == secureBoot,
                      identity.clientArchitecture == architecture,
                      identity.installMode == profile.installMode,
                      identity.unattendedBundleSHA256 == unattendedBundleSHA256 else { continue }
                candidateIdentities.insert(identity)
            }
        }
        guard candidateIdentities.count == 1 else { return nil }
        return candidateIdentities.first
    }
}
