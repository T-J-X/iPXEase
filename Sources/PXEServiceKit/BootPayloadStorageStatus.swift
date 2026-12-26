import Darwin
import Foundation

/// The actual volume holding the shared boot-payload budget. Missing metadata
/// stays unknown; source-media locations do not determine this observation.
public struct BootPayloadStorageVolumeObservation: Sendable, Equatable {
    public let volumeURL: URL?
    public let name: String?
    public let uuid: String?
    public let isInternal: Bool?
    public let isRemovable: Bool?

    public init(
        volumeURL: URL?,
        name: String?,
        uuid: String?,
        isInternal: Bool?,
        isRemovable: Bool?
    ) {
        self.volumeURL = volumeURL
        self.name = name
        self.uuid = uuid
        self.isInternal = isInternal
        self.isRemovable = isRemovable
    }
}

public enum BootPayloadStorageStatusError: Error, LocalizedError, Equatable, Sendable {
    case libraryUnavailable
    case storageUnavailable
    case volumeChanged

    public var errorDescription: String? {
        switch self {
        case .libraryUnavailable:
            "The managed library is not available. Add an image or reconnect its storage, then refresh."
        case .storageUnavailable:
            "Boot-preparation storage could not be read. Reconnect its volume or check library access, then refresh."
        case .volumeChanged:
            "The library storage changed while it was being measured. Refresh to read the current volume."
        }
    }
}

/// A point-in-time advisory read of the same ledger used for admission. It is
/// not a readiness verdict or a recursive measurement of every library file.
public struct BootPayloadStorageStatus: Sendable, Equatable {
    public let measuredAt: Date
    public let capacityRoot: URL
    public let volume: BootPayloadStorageVolumeObservation
    public let budget: BootPayloadStorageBudgetSnapshot

    public init(
        measuredAt: Date,
        capacityRoot: URL,
        volume: BootPayloadStorageVolumeObservation,
        budget: BootPayloadStorageBudgetSnapshot
    ) {
        self.measuredAt = measuredAt
        self.capacityRoot = capacityRoot
        self.volume = volume
        self.budget = budget
    }

    /// Bounded metadata probes bracket the existing capacity provider. No
    /// media is scanned, hashed, prepared, evicted or published by this read.
    static func read(
        from budget: BootPayloadStorageBudget,
        volumeProbe: (URL) throws -> BootPayloadStorageRootObservation = observeRoot,
        now: () -> Date = Date.init
    ) throws -> Self {
        try Task.checkCancellation()
        let before = try volumeProbe(budget.capacityRoot)
        let snapshot = try budget.snapshot()
        let after = try volumeProbe(budget.capacityRoot)
        guard before.hasSameStorageIdentity(as: after) else {
            throw BootPayloadStorageStatusError.volumeChanged
        }
        try Task.checkCancellation()
        return Self(
            measuredAt: now(),
            capacityRoot: budget.capacityRoot,
            volume: after.volume,
            budget: snapshot
        )
    }

    static func observeRoot(_ root: URL) throws -> BootPayloadStorageRootObservation {
        let descriptor = Darwin.open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else {
            throw BootPayloadStorageStatusError.storageUnavailable
        }
        defer { Darwin.close(descriptor) }
        var metadata = stat()
        var filesystem = statfs()
        guard fstat(descriptor, &metadata) == 0,
              (metadata.st_mode & S_IFMT) == S_IFDIR,
              fstatfs(descriptor, &filesystem) == 0 else {
            throw BootPayloadStorageStatusError.storageUnavailable
        }
        // URL instances can cache resource values; each probe requests fresh
        // values so a second observation can detect a remount or replacement.
        var freshRoot = root
        freshRoot.removeAllCachedResourceValues()
        let values = try freshRoot.resourceValues(forKeys: [
            .volumeURLKey,
            .volumeNameKey,
            .volumeUUIDStringKey,
            .volumeIsInternalKey,
            .volumeIsRemovableKey,
        ])
        let filesystemIdentifier = withUnsafeBytes(of: filesystem.f_fsid) { bytes in
            bytes.map { String(format: "%02x", $0) }.joined()
        }
        return BootPayloadStorageRootObservation(
            volume: BootPayloadStorageVolumeObservation(
                volumeURL: values.volume?.standardizedFileURL,
                name: values.volumeName,
                uuid: values.volumeUUIDString,
                isInternal: values.volumeIsInternal,
                isRemovable: values.volumeIsRemovable
            ),
            directoryDevice: UInt64(UInt32(bitPattern: metadata.st_dev)),
            directoryInode: UInt64(metadata.st_ino),
            filesystemIdentifier: filesystemIdentifier
        )
    }
}

/// Private observation identity is retained only for the consistency check;
/// routine operator UI needs the volume label and actual mount location.
struct BootPayloadStorageRootObservation: Sendable, Equatable {
    let volume: BootPayloadStorageVolumeObservation
    let directoryDevice: UInt64
    let directoryInode: UInt64
    let filesystemIdentifier: String

    func hasSameStorageIdentity(as other: Self) -> Bool {
        directoryDevice == other.directoryDevice
            && directoryInode == other.directoryInode
            && filesystemIdentifier == other.filesystemIdentifier
            && volume.volumeURL == other.volume.volumeURL
            && volume.uuid == other.volume.uuid
    }
}
