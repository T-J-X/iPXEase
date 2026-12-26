import CryptoKit
import Foundation

public enum BootCataloguePresentationError: Error, Equatable, Sendable, CustomStringConvertible {
    case invalidValue(String)
    case duplicateEntryID(String)
    case multipleDefaultProfiles

    public var description: String {
        switch self {
        case .invalidValue(let message): message
        case .duplicateEntryID(let identifier):
            "The boot catalogue contains duplicate entry identity \(identifier)."
        case .multipleDefaultProfiles:
            "The boot catalogue contains more than one configured default profile."
        }
    }
}

/// The client-facing catalogue groups. Their declaration order is also their
/// wire and native-presentation order. `needsReview` is restricted to raw,
/// unavailable discovery rows; it is never a profile or selection category.
public enum BootCatalogueCategory: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case windows
    case linux
    case unattended
    case needsReview

    public var id: Self { self }

    public var title: String {
        switch self {
        case .windows: "Windows"
        case .linux: "Linux"
        case .unattended: "Unattended"
        case .needsReview: "Needs review"
        }
    }

    public var sortOrder: Int {
        switch self {
        case .windows: 0
        case .linux: 1
        case .unattended: 2
        case .needsReview: 3
        }
    }
}

/// Exact identity of one prepared payload. Cache reuse is permitted only when
/// this complete value compares equal; a matching image or profile alone is
/// deliberately insufficient.
public struct BootCataloguePayloadIdentity: Codable, Hashable, Sendable {
    public let profileID: UUID
    public let profileRevision: UInt64
    public let imageID: UUID
    public let sourceContentSHA256: String
    public let preparedPayloadSHA256: String

    public init(
        profileID: UUID,
        profileRevision: UInt64,
        imageID: UUID,
        sourceContentSHA256: String,
        preparedPayloadSHA256: String
    ) throws {
        guard profileID != BootCatalogueValidation.zeroUUID,
              imageID != BootCatalogueValidation.zeroUUID,
              (1...UInt64(Int64.max)).contains(profileRevision) else {
            throw BootCataloguePresentationError.invalidValue(
                "The prepared boot payload has an invalid profile or image identity."
            )
        }
        try BootCatalogueValidation.validateDigest(
            sourceContentSHA256,
            field: "source content"
        )
        try BootCatalogueValidation.validateDigest(
            preparedPayloadSHA256,
            field: "prepared payload"
        )
        self.profileID = profileID
        self.profileRevision = profileRevision
        self.imageID = imageID
        self.sourceContentSHA256 = sourceContentSHA256
        self.preparedPayloadSHA256 = preparedPayloadSHA256
    }

    public init(
        profile: BootCatalogueProfileReference,
        preparedPayloadSHA256: String
    ) throws {
        try self.init(
            profileID: profile.profileID,
            profileRevision: profile.revision,
            imageID: profile.media.imageID,
            sourceContentSHA256: profile.media.contentSHA256,
            preparedPayloadSHA256: preparedPayloadSHA256
        )
    }

    private enum CodingKeys: String, CodingKey {
        case profileID, profileRevision, imageID, sourceContentSHA256, preparedPayloadSHA256
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            profileID: values.decode(UUID.self, forKey: .profileID),
            profileRevision: values.decode(UInt64.self, forKey: .profileRevision),
            imageID: values.decode(UUID.self, forKey: .imageID),
            sourceContentSHA256: values.decode(String.self, forKey: .sourceContentSHA256),
            preparedPayloadSHA256: values.decode(String.self, forKey: .preparedPayloadSHA256)
        )
    }
}

/// Truthful client and native-app status. In particular, `.unloaded` carries
/// no payload identity and therefore cannot be mistaken for a cache hit.
public enum BootCatalogueCacheState: Codable, Hashable, Sendable {
    case unloaded
    case preparing
    case loaded(BootCataloguePayloadIdentity)
    case unavailable(reason: String)

    public var title: String {
        switch self {
        case .unloaded: "Unloaded"
        case .preparing: "Preparing"
        case .loaded: "Loaded"
        case .unavailable: "Unavailable"
        }
    }

    public var unavailableReason: String? {
        guard case .unavailable(let reason) = self else { return nil }
        return reason
    }

    public var isSelectable: Bool {
        if case .unavailable = self { return false }
        return true
    }
}

/// Path-free provenance for admitted media. Managed-library media retain no
/// internal relative path here; attached media retain only their typed source
/// and observation identity.
public enum BootCatalogueMediaAuthority: Codable, Hashable, Sendable {
    case managedLibrary
    case attachedSource(
        sourceID: UUID,
        observationID: UUID,
        sourceRevision: UInt64
    )
}

/// Exact verified media identity for either a PXEase-managed image or an
/// attached external source. It contains no filesystem path or bookmark
/// capability.
public struct BootCatalogueVerifiedMediaIdentity: Codable, Hashable, Sendable {
    public let imageID: UUID
    public let authority: BootCatalogueMediaAuthority
    public let contentSHA256: String
    public let byteCount: Int64

    public init(
        imageID: UUID,
        authority: BootCatalogueMediaAuthority,
        contentSHA256: String,
        byteCount: Int64
    ) throws {
        guard imageID != BootCatalogueValidation.zeroUUID,
              byteCount > 0 else {
            throw BootCataloguePresentationError.invalidValue(
                "The verified media identity is incomplete."
            )
        }
        if case .attachedSource(let sourceID, let observationID, let sourceRevision) = authority {
            guard sourceID != BootCatalogueValidation.zeroUUID,
                  observationID != BootCatalogueValidation.zeroUUID,
                  (1...UInt64(Int64.max)).contains(sourceRevision) else {
                throw BootCataloguePresentationError.invalidValue(
                    "The attached-source media authority is incomplete."
                )
            }
        }
        try BootCatalogueValidation.validateDigest(contentSHA256, field: "media content")
        self.imageID = imageID
        self.authority = authority
        self.contentSHA256 = contentSHA256
        self.byteCount = byteCount
    }

    /// Builds a path-free identity for an image owned by the managed library.
    public init(managedImage image: BootImage) throws {
        guard image.relativeISOPath != nil else {
            throw BootCataloguePresentationError.invalidValue(
                "The canonical image is not backed by the managed library."
            )
        }
        try self.init(
            imageID: image.id,
            authority: .managedLibrary,
            contentSHA256: image.sha256,
            byteCount: image.byteCount
        )
    }

    /// Builds the identity only from an enabled, available source and an exact
    /// attached observation. A filename or display path can never satisfy it.
    public init(
        source: LibrarySource,
        observation: DiscoveredLibraryImage,
        image: BootImage
    ) throws {
        try source.validateForPersistence()
        try observation.validateForPersistence()
        guard source.id == observation.sourceID,
              source.isEnabled,
              !source.isAccessReleased,
              source.availability == .available,
              observation.availability == .available,
              let identity = observation.identity,
              identity.state == .attached,
              identity.canonicalImageID == image.id,
              let contentSHA256 = identity.contentSHA256,
              contentSHA256 == image.sha256,
              identity.verifiedByteCount == image.byteCount,
              observation.byteCount == image.byteCount,
              image.relativeISOPath == nil else {
            throw BootCataloguePresentationError.invalidValue(
                "The folder observation is not an available, verified attachment to this canonical image."
            )
        }
        try self.init(
            imageID: image.id,
            authority: .attachedSource(
                sourceID: source.id,
                observationID: observation.id,
                sourceRevision: source.revision
            ),
            contentSHA256: contentSHA256,
            byteCount: image.byteCount
        )
    }

    private enum CodingKeys: String, CodingKey {
        case imageID, authority, contentSHA256, byteCount
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            imageID: values.decode(UUID.self, forKey: .imageID),
            authority: values.decode(BootCatalogueMediaAuthority.self, forKey: .authority),
            contentSHA256: values.decode(String.self, forKey: .contentSHA256),
            byteCount: values.decode(Int64.self, forKey: .byteCount)
        )
    }
}

/// Lightweight proof that an unattended row came from an explicit typed
/// profile configuration, not from its filename or display title.
public struct BootCatalogueAutomatedInstallIdentity: Codable, Hashable, Sendable {
    public let adapter: AutomatedInstallAdapter
    public let recipePackManifestSHA256: String
    public let configurationBundleSHA256: String

    public init(
        adapter: AutomatedInstallAdapter,
        recipePackManifestSHA256: String,
        configurationBundleSHA256: String
    ) throws {
        try BootCatalogueValidation.validateDigest(
            recipePackManifestSHA256,
            field: "automated-install recipe-pack manifest"
        )
        try BootCatalogueValidation.validateDigest(
            configurationBundleSHA256,
            field: "automated-install configuration bundle"
        )
        self.adapter = adapter
        self.recipePackManifestSHA256 = recipePackManifestSHA256
        self.configurationBundleSHA256 = configurationBundleSHA256
    }

    public init(reference: AutomatedInstallConfigurationReference) throws {
        try reference.validateForPersistence()
        try self.init(
            adapter: reference.adapter,
            recipePackManifestSHA256: reference.recipePackManifestSHA256,
            configurationBundleSHA256: reference.bundleAsset.sha256
        )
    }

    public func validate() throws {
        try BootCatalogueValidation.validateDigest(
            recipePackManifestSHA256,
            field: "automated-install recipe-pack manifest"
        )
        try BootCatalogueValidation.validateDigest(
            configurationBundleSHA256,
            field: "automated-install configuration bundle"
        )
    }

    private enum CodingKeys: String, CodingKey {
        case adapter, recipePackManifestSHA256, configurationBundleSHA256
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            adapter: values.decode(AutomatedInstallAdapter.self, forKey: .adapter),
            recipePackManifestSHA256: values.decode(
                String.self,
                forKey: .recipePackManifestSHA256
            ),
            configurationBundleSHA256: values.decode(
                String.self,
                forKey: .configurationBundleSHA256
            )
        )
    }
}

public enum BootCatalogueProfileMode: Codable, Hashable, Sendable {
    case manual
    case unattended(BootCatalogueAutomatedInstallIdentity)
}

/// Profile identity and user-authored menu behavior retained by the
/// catalogue. Payload paths and bytes live behind the selection route.
public struct BootCatalogueProfileReference: Codable, Hashable, Sendable {
    public let profileID: UUID
    public let revision: UInt64
    public let media: BootCatalogueVerifiedMediaIdentity
    public let mediaFamily: OperatingSystemFamily
    public let mode: BootCatalogueProfileMode
    public let isEnabled: Bool
    public let isDefault: Bool
    public let sortOrder: Int
    public let timeoutSeconds: Int
    public let allowedFirmware: [FirmwareMode]

    public var category: BootCatalogueCategory {
        switch mode {
        case .unattended:
            .unattended
        case .manual:
            mediaFamily == .windows ? .windows : .linux
        }
    }

    public init(
        profile: BootProfile,
        image: BootImage,
        media: BootCatalogueVerifiedMediaIdentity
    ) throws {
        try profile.validateForPersistence()
        guard profile.imageID == image.id,
              media.imageID == image.id,
              media.contentSHA256 == image.sha256,
              media.byteCount == image.byteCount,
              profile.customScript == nil else {
            throw BootCataloguePresentationError.invalidValue(
                "The boot profile is not bound to this verified admitted image."
            )
        }
        switch media.authority {
        case .managedLibrary:
            guard image.relativeISOPath != nil else {
                throw BootCataloguePresentationError.invalidValue(
                    "Managed media identity requires a managed-library image."
                )
            }
        case .attachedSource:
            guard image.relativeISOPath == nil else {
                throw BootCataloguePresentationError.invalidValue(
                    "Attached-source media identity cannot identify a managed-library image."
                )
            }
        }

        let mode: BootCatalogueProfileMode
        switch profile.installMode {
        case .manual:
            guard Self.manualCategory(for: image.operatingSystem.family) != nil else {
                throw BootCataloguePresentationError.invalidValue(
                    "The manual profile has no verified Windows or Linux catalogue category."
                )
            }
            mode = .manual
        case .automated:
            guard let automatedInstall = profile.automatedInstall,
                  automatedInstall.adapter.supports(image.operatingSystem.family) else {
                throw BootCataloguePresentationError.invalidValue(
                    "The unattended profile is not explicitly configured for this verified media family."
                )
            }
            mode = .unattended(try BootCatalogueAutomatedInstallIdentity(reference: automatedInstall))
        }

        self.profileID = profile.id
        self.revision = profile.revision
        self.media = media
        self.mediaFamily = image.operatingSystem.family
        self.mode = mode
        self.isEnabled = profile.isEnabled
        self.isDefault = profile.isDefault
        self.sortOrder = profile.sortOrder
        self.timeoutSeconds = profile.timeoutSeconds
        self.allowedFirmware = profile.allowedFirmware
    }

    public init(
        profileID: UUID,
        revision: UInt64,
        media: BootCatalogueVerifiedMediaIdentity,
        mediaFamily: OperatingSystemFamily,
        mode: BootCatalogueProfileMode,
        isEnabled: Bool,
        isDefault: Bool,
        sortOrder: Int,
        timeoutSeconds: Int,
        allowedFirmware: [FirmwareMode]
    ) throws {
        guard profileID != BootCatalogueValidation.zeroUUID,
              (1...UInt64(Int64.max)).contains(revision),
              sortOrder >= 0,
              sortOrder < 10_000,
              (0...300).contains(timeoutSeconds),
              !allowedFirmware.isEmpty,
              Set(allowedFirmware).count == allowedFirmware.count,
              !isDefault || isEnabled else {
            throw BootCataloguePresentationError.invalidValue(
                "The boot catalogue profile settings are invalid."
            )
        }
        switch mode {
        case .manual:
            guard Self.manualCategory(for: mediaFamily) != nil else {
                throw BootCataloguePresentationError.invalidValue(
                    "A manual catalogue profile must have a typed Windows or Linux family."
                )
            }
        case .unattended(let automation):
            try automation.validate()
            guard automation.adapter.supports(mediaFamily) else {
                throw BootCataloguePresentationError.invalidValue(
                    "The unattended adapter does not support the verified media family."
                )
            }
        }
        self.profileID = profileID
        self.revision = revision
        self.media = media
        self.mediaFamily = mediaFamily
        self.mode = mode
        self.isEnabled = isEnabled
        self.isDefault = isDefault
        self.sortOrder = sortOrder
        self.timeoutSeconds = timeoutSeconds
        self.allowedFirmware = allowedFirmware
    }

    public var unattendedPublicationBlockReason: String? {
        guard case .unattended(let identity) = mode else { return nil }
        return identity.adapter.publicationBlockReason?.serviceMessage
    }

    private static func manualCategory(
        for family: OperatingSystemFamily
    ) -> BootCatalogueCategory? {
        switch family {
        case .windows: .windows
        case .ubuntu, .debian, .fedora, .archLinux: .linux
        case .custom, .unknown: nil
        }
    }

    private enum CodingKeys: String, CodingKey {
        case profileID, revision, media, mediaFamily, mode, isEnabled, isDefault
        case sortOrder, timeoutSeconds, allowedFirmware
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            profileID: values.decode(UUID.self, forKey: .profileID),
            revision: values.decode(UInt64.self, forKey: .revision),
            media: values.decode(BootCatalogueVerifiedMediaIdentity.self, forKey: .media),
            mediaFamily: values.decode(OperatingSystemFamily.self, forKey: .mediaFamily),
            mode: values.decode(BootCatalogueProfileMode.self, forKey: .mode),
            isEnabled: values.decode(Bool.self, forKey: .isEnabled),
            isDefault: values.decode(Bool.self, forKey: .isDefault),
            sortOrder: values.decode(Int.self, forKey: .sortOrder),
            timeoutSeconds: values.decode(Int.self, forKey: .timeoutSeconds),
            allowedFirmware: values.decode([FirmwareMode].self, forKey: .allowedFirmware)
        )
    }
}

/// A scanned but unadmitted folder item. The category must be supplied by a
/// typed inspector; no API derives it from `filename`. An inspector that has
/// no deterministic family result uses `needsReview` rather than guessing.
public struct BootCatalogueDiscoveryReference: Codable, Hashable, Sendable {
    public let sourceID: UUID
    public let observationID: UUID
    public let category: BootCatalogueCategory
    public let availability: DiscoveredLibraryImageAvailability
    public let sortOrder: Int

    public init(
        sourceID: UUID,
        observationID: UUID,
        category: BootCatalogueCategory,
        availability: DiscoveredLibraryImageAvailability,
        sortOrder: Int
    ) throws {
        guard sourceID != BootCatalogueValidation.zeroUUID,
              observationID != BootCatalogueValidation.zeroUUID,
              category != .unattended,
              sortOrder >= 0 else {
            throw BootCataloguePresentationError.invalidValue(
                "A discovered folder item requires stable identity and an explicit Windows, Linux, or needs-review category."
            )
        }
        self.sourceID = sourceID
        self.observationID = observationID
        self.category = category
        self.availability = availability
        self.sortOrder = sortOrder
    }

    public init(
        observation: DiscoveredLibraryImage,
        category: BootCatalogueCategory,
        sortOrder: Int
    ) throws {
        try observation.validateForPersistence()
        try self.init(
            sourceID: observation.sourceID,
            observationID: observation.id,
            category: category,
            availability: observation.availability,
            sortOrder: sortOrder
        )
    }

    public var defaultUnavailableReason: String {
        switch availability {
        case .available:
            category == .needsReview
                ? "Media family is unknown. Add and verify in IPXease."
                : "Add and verify in IPXease."
        case .offline:
            "The source folder is offline. Reconnect it, then add and verify in IPXease."
        case .missing:
            "The source item is missing. Restore it, then add and verify in IPXease."
        case .changed:
            "The source item changed. Verify its current bytes in IPXease."
        case .permissionBlocked:
            "Folder permission is required before IPXease can verify this item."
        }
    }

    private enum CodingKeys: String, CodingKey {
        case sourceID, observationID, category, availability, sortOrder
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            sourceID: values.decode(UUID.self, forKey: .sourceID),
            observationID: values.decode(UUID.self, forKey: .observationID),
            category: values.decode(BootCatalogueCategory.self, forKey: .category),
            availability: values.decode(
                DiscoveredLibraryImageAvailability.self,
                forKey: .availability
            ),
            sortOrder: values.decode(Int.self, forKey: .sortOrder)
        )
    }
}

public enum BootCatalogueEntryOrigin: Codable, Hashable, Sendable {
    case discovery(BootCatalogueDiscoveryReference)
    case profile(BootCatalogueProfileReference)
}

/// Generation-scoped random capability issued by the backend for one
/// selectable row. `token` must be freshly generated for each publication;
/// the stable presentation ID is intentionally not accepted as a route.
public struct BootCatalogueSelectionCapability: Codable, Hashable, Sendable {
    public let generationID: UUID
    public let token: String
    public let selectionPath: ManagedRelativePath

    public init(generationID: UUID, token: String) throws {
        guard generationID != BootCatalogueValidation.zeroUUID else {
            throw BootCataloguePresentationError.invalidValue(
                "The boot catalogue selection generation is invalid."
            )
        }
        try BootCatalogueValidation.validateDigest(token, field: "selection capability")
        self.generationID = generationID
        self.token = token
        self.selectionPath = try ManagedRelativePath(
            "boot/catalogue/select/\(token).ipxe"
        )
    }

    private enum CodingKeys: String, CodingKey { case generationID, token }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            generationID: values.decode(UUID.self, forKey: .generationID),
            token: values.decode(String.self, forKey: .token)
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(generationID, forKey: .generationID)
        try values.encode(token, forKey: .token)
    }
}

/// One lightweight row used by both iPXE and native presentation. Selectable
/// entries always point to a dynamic backend route; no cached payload path is
/// embedded in the catalogue itself.
public struct BootCatalogueEntry: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let category: BootCatalogueCategory
    public let origin: BootCatalogueEntryOrigin
    public let cacheState: BootCatalogueCacheState
    public let selectionCapability: BootCatalogueSelectionCapability?

    public var selectionPath: ManagedRelativePath? {
        selectionCapability?.selectionPath
    }

    public var profile: BootCatalogueProfileReference? {
        guard case .profile(let profile) = origin else { return nil }
        return profile
    }

    public var isEnabled: Bool { profile?.isEnabled ?? false }
    public var isDefault: Bool { profile?.isDefault ?? false }
    public var sortOrder: Int {
        switch origin {
        case .discovery(let discovery): discovery.sortOrder
        case .profile(let profile): profile.sortOrder
        }
    }
    public var timeoutSeconds: Int? { profile?.timeoutSeconds }
    public var allowedFirmware: [FirmwareMode] {
        profile?.allowedFirmware ?? FirmwareMode.allCases
    }
    public var isSelectable: Bool {
        cacheState.isSelectable && selectionCapability != nil
    }

    public init(
        discovery: BootCatalogueDiscoveryReference,
        title: String,
        subtitle: String? = nil,
        unavailableReason: String? = nil
    ) throws {
        try self.init(
            id: Self.discoveryID(discovery.observationID),
            title: title,
            subtitle: subtitle,
            category: discovery.category,
            origin: .discovery(discovery),
            cacheState: .unavailable(
                reason: unavailableReason ?? discovery.defaultUnavailableReason
            ),
            selectionCapability: nil
        )
    }

    public init(
        profile: BootCatalogueProfileReference,
        title: String,
        subtitle: String? = nil,
        cacheState: BootCatalogueCacheState,
        selectionCapability: BootCatalogueSelectionCapability?
    ) throws {
        try self.init(
            id: Self.profileID(profile.profileID),
            title: title,
            subtitle: subtitle,
            category: profile.category,
            origin: .profile(profile),
            cacheState: cacheState,
            selectionCapability: selectionCapability
        )
    }

    private init(
        id: String,
        title: String,
        subtitle: String?,
        category: BootCatalogueCategory,
        origin: BootCatalogueEntryOrigin,
        cacheState: BootCatalogueCacheState,
        selectionCapability: BootCatalogueSelectionCapability?
    ) throws {
        try IPXEScriptRenderer.validateIdentifier(id)
        try BootCatalogueValidation.validateText(title, field: "catalogue entry title", required: true)
        if let subtitle {
            try BootCatalogueValidation.validateText(
                subtitle,
                field: "catalogue entry subtitle",
                required: false
            )
        }
        if case .unavailable(let reason) = cacheState {
            try BootCatalogueValidation.validateText(
                reason,
                field: "catalogue unavailability reason",
                required: true
            )
        }

        switch origin {
        case .discovery(let discovery):
            guard id == Self.discoveryID(discovery.observationID),
                  category == discovery.category,
                  !cacheState.isSelectable,
                  selectionCapability == nil else {
                throw BootCataloguePresentationError.invalidValue(
                    "A raw folder discovery must remain visible, disabled, and path-free."
                )
            }
        case .profile(let profile):
            guard id == Self.profileID(profile.profileID),
                  category == profile.category else {
                throw BootCataloguePresentationError.invalidValue(
                    "The catalogue profile entry identity or category changed."
                )
            }
            if cacheState.isSelectable {
                guard profile.isEnabled,
                      profile.unattendedPublicationBlockReason == nil,
                      selectionCapability != nil else {
                    throw BootCataloguePresentationError.invalidValue(
                        "Only an enabled, publication-eligible profile may expose its opaque selection route."
                    )
                }
            } else if selectionCapability != nil {
                throw BootCataloguePresentationError.invalidValue(
                    "An unavailable catalogue profile cannot expose a selection route."
                )
            }
            if case .loaded(let identity) = cacheState {
                guard identity.profileID == profile.profileID,
                      identity.profileRevision == profile.revision,
                      identity.imageID == profile.media.imageID,
                      identity.sourceContentSHA256 == profile.media.contentSHA256 else {
                    throw BootCataloguePresentationError.invalidValue(
                        "The Loaded state is not bound to the exact profile and source-media identity."
                    )
                }
            }
        }

        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.category = category
        self.origin = origin
        self.cacheState = cacheState
        self.selectionCapability = selectionCapability
    }

    public var statusDetail: String {
        switch cacheState {
        case .loaded:
            "Prepared payload cached for this exact profile and media identity."
        case .unloaded:
            "No prepared payload is cached; selecting this entry prepares it on demand."
        case .preparing:
            "Preparation is in progress; selecting this entry continues when it is ready."
        case .unavailable(let reason):
            reason
        }
    }

    private static func discoveryID(_ id: UUID) -> String {
        opaqueID(
            namespace: "dev.pxestudio.boot-catalogue.discovery.v1",
            values: [id.uuidString.lowercased()]
        )
    }

    private static func profileID(_ id: UUID) -> String {
        opaqueID(
            namespace: "dev.pxestudio.boot-catalogue.profile.v1",
            values: [id.uuidString.lowercased()]
        )
    }

    private static func opaqueID(namespace: String, values: [String]) -> String {
        let bytes = ([namespace] + values).joined(separator: "\n")
        let digest = SHA256.hash(data: Data(bytes.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        return "catalogue-\(digest)"
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, subtitle, category, origin, cacheState, selectionCapability
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: values.decode(String.self, forKey: .id),
            title: values.decode(String.self, forKey: .title),
            subtitle: values.decodeIfPresent(String.self, forKey: .subtitle),
            category: values.decode(BootCatalogueCategory.self, forKey: .category),
            origin: values.decode(BootCatalogueEntryOrigin.self, forKey: .origin),
            cacheState: values.decode(BootCatalogueCacheState.self, forKey: .cacheState),
            selectionCapability: values.decodeIfPresent(
                BootCatalogueSelectionCapability.self,
                forKey: .selectionCapability
            )
        )
    }
}

public struct BootCatalogueSection: Codable, Hashable, Sendable, Identifiable {
    public let category: BootCatalogueCategory
    public let entries: [BootCatalogueEntry]

    public var id: BootCatalogueCategory { category }
}

/// Complete immutable presentation snapshot. It does not own source access,
/// preparation, publication, or cache bytes.
public struct BootCatalogueSnapshot: Codable, Hashable, Sendable {
    public static let maximumEntries = 2_048

    public let generationID: UUID
    public let revision: UInt64
    public let entries: [BootCatalogueEntry]
    public let observedAt: Date

    public init(
        generationID: UUID,
        revision: UInt64,
        entries: [BootCatalogueEntry],
        observedAt: Date = Date()
    ) throws {
        guard generationID != BootCatalogueValidation.zeroUUID,
              (1...UInt64(Int64.max)).contains(revision),
              entries.count <= Self.maximumEntries,
              observedAt.timeIntervalSinceReferenceDate.isFinite else {
            throw BootCataloguePresentationError.invalidValue(
                "The boot catalogue revision, size, or observation time is invalid."
            )
        }
        var identifiers: Set<String> = []
        for entry in entries where !identifiers.insert(entry.id).inserted {
            throw BootCataloguePresentationError.duplicateEntryID(entry.id)
        }
        guard entries.allSatisfy({ entry in
            entry.selectionCapability?.generationID == generationID
                || entry.selectionCapability == nil
        }) else {
            throw BootCataloguePresentationError.invalidValue(
                "A selection capability is not bound to this catalogue generation."
            )
        }
        guard entries.filter(\.isDefault).count <= 1 else {
            throw BootCataloguePresentationError.multipleDefaultProfiles
        }
        self.generationID = generationID
        self.revision = revision
        self.entries = entries
        self.observedAt = observedAt
    }

    public var orderedEntries: [BootCatalogueEntry] {
        entries.sorted { lhs, rhs in
            if lhs.category.sortOrder != rhs.category.sortOrder {
                return lhs.category.sortOrder < rhs.category.sortOrder
            }
            if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
            return lhs.id < rhs.id
        }
    }

    /// Includes empty sections so Windows, Linux, Unattended, and Needs review
    /// never change order or disappear from status presentation.
    public var sections: [BootCatalogueSection] {
        BootCatalogueCategory.allCases.map { category in
            BootCatalogueSection(
                category: category,
                entries: orderedEntries.filter { $0.category == category }
            )
        }
    }

    public func defaultEntry(for firmware: FirmwareMode) -> BootCatalogueEntry? {
        orderedEntries.first {
            $0.isDefault && $0.isSelectable && $0.allowedFirmware.contains(firmware)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case generationID, revision, entries, observedAt
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            generationID: values.decode(UUID.self, forKey: .generationID),
            revision: values.decode(UInt64.self, forKey: .revision),
            entries: values.decode([BootCatalogueEntry].self, forKey: .entries),
            observedAt: values.decode(Date.self, forKey: .observedAt)
        )
    }
}

private enum BootCatalogueValidation {
    static let zeroUUID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    static func validateDigest(_ value: String, field: String) throws {
        guard value.utf8.count == 64,
              value.utf8.allSatisfy({ byte in
                  (48...57).contains(byte) || (97...102).contains(byte)
              }) else {
            throw BootCataloguePresentationError.invalidValue(
                "The \(field) identity is not a lowercase SHA-256 digest."
            )
        }
    }

    static func validateText(
        _ value: String,
        field: String,
        required: Bool
    ) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!required || !trimmed.isEmpty),
              value.utf8.count <= 1_024,
              !value.contains("\0"),
              !value.contains("\r"),
              !value.contains("\n") else {
            throw BootCataloguePresentationError.invalidValue(
                "The \(field) is empty, unsafe, or too long."
            )
        }
    }
}
