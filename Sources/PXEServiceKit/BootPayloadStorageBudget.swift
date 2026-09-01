import Darwin
import Foundation

public enum BootPayloadStorageKind: String, Codable, CaseIterable, Hashable, Sendable {
    case mediaCache
    case preparedGeneration
    case activeGeneration
    case previousGeneration
    case retainedGeneration
}

public enum BootPayloadStorageBudgetError: Error, LocalizedError, Equatable, Sendable {
    case invalid(String)
    case capacityExceeded
    case reservationMissing
    case committedSizeExceededReservation
    case committedChargeInvalid

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): message
        case .capacityExceeded:
            "Boot payload storage cannot preserve its free-space reserve. Remove an unpinned cached payload and retry."
        case .reservationMissing:
            "The boot payload storage reservation is missing or was already consumed."
        case .committedSizeExceededReservation:
            "The committed boot payload exceeded its conservative storage reservation."
        case .committedChargeInvalid:
            "The committed boot payload no longer matches its owner-validated storage identity."
        }
    }
}

public struct BootPayloadStorageReservation: Hashable, Sendable {
    public let id: UUID
    public let ownerID: String
    public let chargeID: String
    public let kind: BootPayloadStorageKind
    public let maximumPhysicalBytes: Int64
    public let reusesCommittedCharge: Bool

    fileprivate init(
        id: UUID = UUID(),
        ownerID: String,
        chargeID: String,
        kind: BootPayloadStorageKind,
        maximumPhysicalBytes: Int64,
        reusesCommittedCharge: Bool
    ) {
        self.id = id
        self.ownerID = ownerID
        self.chargeID = chargeID
        self.kind = kind
        self.maximumPhysicalBytes = maximumPhysicalBytes
        self.reusesCommittedCharge = reusesCommittedCharge
    }
}

public struct BootPayloadStorageCharge: Hashable, Sendable {
    public let ownerID: String
    public let chargeID: String
    public let kind: BootPayloadStorageKind
    public var physicalBytes: Int64
    public var lastAccessedAt: Date
    public var pinCount: Int
    public var isEvictable: Bool

    public init(
        ownerID: String,
        chargeID: String,
        kind: BootPayloadStorageKind,
        physicalBytes: Int64,
        lastAccessedAt: Date,
        pinCount: Int,
        isEvictable: Bool
    ) throws {
        guard Self.validIdentifier(ownerID), Self.validIdentifier(chargeID),
              physicalBytes >= 0, pinCount >= 0 else {
            throw BootPayloadStorageBudgetError.invalid(
                "A boot payload storage charge is malformed."
            )
        }
        self.ownerID = ownerID
        self.chargeID = chargeID
        self.kind = kind
        self.physicalBytes = physicalBytes
        self.lastAccessedAt = lastAccessedAt
        self.pinCount = pinCount
        self.isEvictable = isEvictable
    }

    fileprivate static func validIdentifier(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 1_024
            && !value.contains("\0") && !value.contains("\r") && !value.contains("\n")
    }
}

public struct BootPayloadStorageBudgetSnapshot: Sendable, Equatable {
    public let configuredCeilingBytes: Int64
    public let minimumFreeSpaceReserveBytes: Int64
    public let committedPhysicalBytes: Int64
    public let pendingMaximumPhysicalBytes: Int64
    public let availableCapacityBytes: Int64?
    public let charges: [BootPayloadStorageCharge]
}

/// One process-wide physical-storage admission ledger per managed library.
///
/// Reservations charge conservative copy fallback before source bytes are
/// opened. Commit replaces that maximum with measured allocated bytes. Active,
/// Previous, prepared, and media-cache artifacts share the same ceiling and
/// current-volume free-space floor. Eviction is delegated to the exact owner;
/// the ledger never deletes a path itself.
public final class BootPayloadStorageBudget: @unchecked Sendable {
    public typealias Evictor = @Sendable (String) async -> Bool
    public typealias CommittedValidator = @Sendable (
        String,
        BootPayloadStorageKind
    ) async -> Bool
    public static let defaultConfiguredCeilingBytes: Int64 = 64 * 1_024 * 1_024 * 1_024
    public static let defaultMinimumFreeSpaceReserveBytes: Int64 = 10 * 1_024 * 1_024 * 1_024

    private struct ChargeKey: Hashable {
        let ownerID: String
        let chargeID: String
    }

    private final class Registry: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [String: BootPayloadStorageBudget] = [:]

        func value(
            for root: URL,
            configuredCeilingBytes: Int64,
            minimumFreeSpaceReserveBytes: Int64
        ) throws -> BootPayloadStorageBudget {
            try lock.withLock {
                if let existing = values[root.path] {
                    guard existing.configuredCeilingBytes == configuredCeilingBytes,
                          existing.minimumFreeSpaceReserveBytes == minimumFreeSpaceReserveBytes else {
                        throw BootPayloadStorageBudgetError.invalid(
                            "The shared boot payload storage root was requested with conflicting limits."
                        )
                    }
                    return existing
                }
                let created = try BootPayloadStorageBudget(
                    capacityRoot: root,
                    configuredCeilingBytes: configuredCeilingBytes,
                    minimumFreeSpaceReserveBytes: minimumFreeSpaceReserveBytes
                )
                values[root.path] = created
                return created
            }
        }
    }

    private static let registry = Registry()

    public let capacityRoot: URL
    public let configuredCeilingBytes: Int64
    public let minimumFreeSpaceReserveBytes: Int64

    private let availableCapacity: @Sendable (URL) throws -> Int64?
    private let lock = NSLock()
    private var charges: [ChargeKey: BootPayloadStorageCharge] = [:]
    private var reservations: [UUID: BootPayloadStorageReservation] = [:]
    private var evictors: [String: Evictor] = [:]
    private var committedValidators: [String: CommittedValidator] = [:]
    private var evictionInFlight: Set<ChargeKey> = []

    public init(
        capacityRoot: URL,
        configuredCeilingBytes: Int64 = defaultConfiguredCeilingBytes,
        minimumFreeSpaceReserveBytes: Int64 = defaultMinimumFreeSpaceReserveBytes,
        availableCapacity: @escaping @Sendable (URL) throws -> Int64? = BootPayloadStorageBudget.defaultAvailableCapacity
    ) throws {
        guard capacityRoot.isFileURL, capacityRoot.path.hasPrefix("/"),
              configuredCeilingBytes > 0,
              minimumFreeSpaceReserveBytes >= 0,
              minimumFreeSpaceReserveBytes < Int64.max - configuredCeilingBytes else {
            throw BootPayloadStorageBudgetError.invalid(
                "The boot payload storage budget configuration is invalid."
            )
        }
        self.capacityRoot = capacityRoot.standardizedFileURL
        self.configuredCeilingBytes = configuredCeilingBytes
        self.minimumFreeSpaceReserveBytes = minimumFreeSpaceReserveBytes
        self.availableCapacity = availableCapacity
    }

    public static func shared(
        for libraryRoot: URL,
        configuredCeilingBytes: Int64 = defaultConfiguredCeilingBytes,
        minimumFreeSpaceReserveBytes: Int64 = defaultMinimumFreeSpaceReserveBytes
    ) throws -> BootPayloadStorageBudget {
        let root = libraryRoot.standardizedFileURL
        guard root.isFileURL, root.path.hasPrefix("/") else {
            throw BootPayloadStorageBudgetError.invalid(
                "The shared boot payload storage root is invalid."
            )
        }
        return try registry.value(
            for: root,
            configuredCeilingBytes: configuredCeilingBytes,
            minimumFreeSpaceReserveBytes: minimumFreeSpaceReserveBytes
        )
    }

    public func registerEvictor(ownerID: String, _ evictor: @escaping Evictor) throws {
        guard BootPayloadStorageCharge.validIdentifier(ownerID) else {
            throw BootPayloadStorageBudgetError.invalid(
                "The boot payload storage owner identity is invalid."
            )
        }
        lock.withLock { evictors[ownerID] = evictor }
    }

    public func registerCommittedValidator(
        ownerID: String,
        _ validator: @escaping CommittedValidator
    ) throws {
        guard BootPayloadStorageCharge.validIdentifier(ownerID) else {
            throw BootPayloadStorageBudgetError.invalid(
                "The boot payload storage owner identity is invalid."
            )
        }
        lock.withLock { committedValidators[ownerID] = validator }
    }

    /// Atomically replaces one owner's observed committed charges. Pending
    /// reservations remain intact and continue to count against admission.
    public func replaceCharges(
        ownerID: String,
        with replacement: [BootPayloadStorageCharge]
    ) throws {
        guard BootPayloadStorageCharge.validIdentifier(ownerID),
              replacement.allSatisfy({ $0.ownerID == ownerID }),
              Set(replacement.map(\.chargeID)).count == replacement.count else {
            throw BootPayloadStorageBudgetError.invalid(
                "The replacement boot payload storage charges are invalid."
            )
        }
        lock.withLock {
            charges = charges.filter { $0.key.ownerID != ownerID }
            for charge in replacement {
                charges[ChargeKey(ownerID: ownerID, chargeID: charge.chargeID)] = charge
            }
        }
    }

    public func upsertCharge(_ charge: BootPayloadStorageCharge) {
        lock.withLock {
            charges[ChargeKey(ownerID: charge.ownerID, chargeID: charge.chargeID)] = charge
        }
    }

    public func updateCharge(
        ownerID: String,
        chargeID: String,
        lastAccessedAt: Date,
        pinCount: Int,
        isEvictable: Bool
    ) {
        lock.withLock {
            let key = ChargeKey(ownerID: ownerID, chargeID: chargeID)
            guard var charge = charges[key] else { return }
            charge.lastAccessedAt = lastAccessedAt
            charge.pinCount = max(0, pinCount)
            charge.isEvictable = isEvictable
            charges[key] = charge
        }
    }

    public func releaseCharge(ownerID: String, chargeID: String) {
        lock.withLock {
            let key = ChargeKey(ownerID: ownerID, chargeID: chargeID)
            charges.removeValue(forKey: key)
            evictionInFlight.remove(key)
        }
    }

    /// Reserves fallback physical cost and, when necessary, asks exact owners
    /// to evict deterministic unpinned LRU charges before admitting the token.
    public func reserve(
        ownerID: String,
        chargeID: String,
        kind: BootPayloadStorageKind,
        maximumPhysicalBytes: Int64,
        now: Date = Date()
    ) async throws -> BootPayloadStorageReservation {
        guard BootPayloadStorageCharge.validIdentifier(ownerID),
              BootPayloadStorageCharge.validIdentifier(chargeID),
              maximumPhysicalBytes > 0,
              maximumPhysicalBytes <= configuredCeilingBytes else {
            throw BootPayloadStorageBudgetError.invalid(
                "The boot payload storage reservation is invalid."
            )
        }
        let requestedKey = ChargeKey(ownerID: ownerID, chargeID: chargeID)
        var attemptedEvictions = Set<ChargeKey>()
        while true {
            let decision: ReservationDecision = try lock.withLock {
                if let existing = charges[requestedKey] {
                    guard existing.kind == kind else {
                        throw BootPayloadStorageBudgetError.invalid(
                            "A boot payload charge identity was reused for a different storage kind."
                        )
                    }
                    guard let validator = committedValidators[ownerID] else {
                        return .denied
                    }
                    return .validateCommitted(
                        BootPayloadStorageReservation(
                            ownerID: ownerID,
                            chargeID: chargeID,
                            kind: kind,
                            maximumPhysicalBytes: 0,
                            reusesCommittedCharge: true
                        ),
                        validator
                    )
                }
                let committed = charges.values.reduce(Int64(0)) {
                    Self.addingWithoutOverflow($0, $1.physicalBytes)
                }
                let pending = reservations.values.reduce(Int64(0)) {
                    Self.addingWithoutOverflow($0, $1.maximumPhysicalBytes)
                }
                let withinCeiling = committed <= configuredCeilingBytes
                    && pending <= configuredCeilingBytes - committed
                    && maximumPhysicalBytes <= configuredCeilingBytes - committed - pending
                let available = try availableCapacity(capacityRoot)
                guard available != nil || minimumFreeSpaceReserveBytes == 0 else {
                    return .denied
                }
                let withinFreeSpace: Bool
                if let available {
                    let (pendingAndNew, firstOverflow) = pending.addingReportingOverflow(
                        maximumPhysicalBytes
                    )
                    let (required, secondOverflow) = pendingAndNew.addingReportingOverflow(
                        minimumFreeSpaceReserveBytes
                    )
                    withinFreeSpace = !firstOverflow && !secondOverflow && available >= required
                } else {
                    withinFreeSpace = true
                }
                if withinCeiling && withinFreeSpace {
                    let reservation = BootPayloadStorageReservation(
                        ownerID: ownerID,
                        chargeID: chargeID,
                        kind: kind,
                        maximumPhysicalBytes: maximumPhysicalBytes,
                        reusesCommittedCharge: false
                    )
                    reservations[reservation.id] = reservation
                    return .admitted(reservation)
                }
                let candidate = charges
                    .filter { key, charge in
                        key != requestedKey
                            && !attemptedEvictions.contains(key)
                            && !evictionInFlight.contains(key)
                            && charge.isEvictable
                            && charge.pinCount == 0
                            && evictors[charge.ownerID] != nil
                    }
                    .min { lhs, rhs in
                        if lhs.value.lastAccessedAt == rhs.value.lastAccessedAt {
                            if lhs.key.ownerID == rhs.key.ownerID {
                                return lhs.key.chargeID < rhs.key.chargeID
                            }
                            return lhs.key.ownerID < rhs.key.ownerID
                        }
                        return lhs.value.lastAccessedAt < rhs.value.lastAccessedAt
                    }
                guard let candidate,
                      let evictor = evictors[candidate.value.ownerID] else {
                    return .denied
                }
                evictionInFlight.insert(candidate.key)
                return .evict(candidate.key, evictor)
            }
            switch decision {
            case .admitted(let reservation):
                return reservation
            case .denied:
                throw BootPayloadStorageBudgetError.capacityExceeded
            case .validateCommitted(let reservation, let validator):
                guard await validator(reservation.chargeID, reservation.kind) else {
                    throw BootPayloadStorageBudgetError.committedChargeInvalid
                }
                return reservation
            case .evict(let key, let evictor):
                attemptedEvictions.insert(key)
                let removed = await evictor(key.chargeID)
                lock.withLock {
                    evictionInFlight.remove(key)
                    if removed { charges.removeValue(forKey: key) }
                }
            }
        }
    }

    public func commit(
        _ reservation: BootPayloadStorageReservation,
        actualPhysicalBytes: Int64,
        lastAccessedAt: Date = Date(),
        pinCount: Int,
        isEvictable: Bool
    ) throws {
        guard actualPhysicalBytes >= 0, pinCount >= 0 else {
            throw BootPayloadStorageBudgetError.invalid(
                "The committed boot payload storage charge is invalid."
            )
        }
        try lock.withLock {
            if reservation.reusesCommittedCharge {
                let key = ChargeKey(
                    ownerID: reservation.ownerID,
                    chargeID: reservation.chargeID
                )
                guard var charge = charges[key] else {
                    throw BootPayloadStorageBudgetError.reservationMissing
                }
                charge.lastAccessedAt = lastAccessedAt
                charge.pinCount = pinCount
                charge.isEvictable = isEvictable
                charges[key] = charge
                return
            }
            guard reservations.removeValue(forKey: reservation.id) == reservation else {
                throw BootPayloadStorageBudgetError.reservationMissing
            }
            guard actualPhysicalBytes <= reservation.maximumPhysicalBytes else {
                throw BootPayloadStorageBudgetError.committedSizeExceededReservation
            }
            let charge = try BootPayloadStorageCharge(
                ownerID: reservation.ownerID,
                chargeID: reservation.chargeID,
                kind: reservation.kind,
                physicalBytes: actualPhysicalBytes,
                lastAccessedAt: lastAccessedAt,
                pinCount: pinCount,
                isEvictable: isEvictable
            )
            charges[ChargeKey(
                ownerID: reservation.ownerID,
                chargeID: reservation.chargeID
            )] = charge
        }
    }

    public func cancel(_ reservation: BootPayloadStorageReservation) {
        guard !reservation.reusesCommittedCharge else { return }
        lock.withLock { _ = reservations.removeValue(forKey: reservation.id) }
    }

    public func snapshot() throws -> BootPayloadStorageBudgetSnapshot {
        try lock.withLock {
            BootPayloadStorageBudgetSnapshot(
                configuredCeilingBytes: configuredCeilingBytes,
                minimumFreeSpaceReserveBytes: minimumFreeSpaceReserveBytes,
                committedPhysicalBytes: charges.values.reduce(Int64(0)) {
                    Self.addingWithoutOverflow($0, $1.physicalBytes)
                },
                pendingMaximumPhysicalBytes: reservations.values.reduce(Int64(0)) {
                    Self.addingWithoutOverflow($0, $1.maximumPhysicalBytes)
                },
                availableCapacityBytes: try availableCapacity(capacityRoot),
                charges: charges.values.sorted {
                    if $0.ownerID == $1.ownerID { return $0.chargeID < $1.chargeID }
                    return $0.ownerID < $1.ownerID
                }
            )
        }
    }

    public static func allocatedByteCount(of url: URL) throws -> Int64 {
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0 else {
            throw BootPayloadStorageBudgetError.invalid(
                "A committed boot payload could not be measured."
            )
        }
        switch metadata.st_mode & S_IFMT {
        case S_IFREG:
            guard metadata.st_nlink == 1 else {
                throw BootPayloadStorageBudgetError.invalid(
                    "A committed boot payload has unsafe link identity."
                )
            }
            return Int64(metadata.st_blocks) * 512
        case S_IFDIR:
            var total = Int64(metadata.st_blocks) * 512
            let enumerator = FileManager.default.enumerator(
                at: url,
                includingPropertiesForKeys: nil,
                options: []
            )
            while let item = enumerator?.nextObject() as? URL {
                var child = stat()
                guard lstat(item.path, &child) == 0 else {
                    throw BootPayloadStorageBudgetError.invalid(
                        "A committed boot payload tree changed during measurement."
                    )
                }
                switch child.st_mode & S_IFMT {
                case S_IFREG:
                    guard child.st_nlink == 1 else {
                        throw BootPayloadStorageBudgetError.invalid(
                            "A committed boot payload tree contains an unsafe link."
                        )
                    }
                    total = addingWithoutOverflow(total, Int64(child.st_blocks) * 512)
                case S_IFDIR:
                    total = addingWithoutOverflow(total, Int64(child.st_blocks) * 512)
                default:
                    throw BootPayloadStorageBudgetError.invalid(
                        "A committed boot payload tree contains an unsupported item."
                    )
                }
            }
            return total
        default:
            throw BootPayloadStorageBudgetError.invalid(
                "A committed boot payload has an unsupported filesystem type."
            )
        }
    }

    public static func defaultAvailableCapacity(at url: URL) throws -> Int64? {
        let resourceValues = try? url.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey]
        )
        return trustworthyAvailableCapacity(
            at: url,
            importantUsageCapacity: resourceValues?.volumeAvailableCapacityForImportantUsage
        )
    }

    static func trustworthyAvailableCapacity(
        at url: URL,
        importantUsageCapacity: Int64?
    ) -> Int64? {
        if let importantUsageCapacity, importantUsageCapacity >= 0 {
            return importantUsageCapacity
        }
        var filesystem = statfs()
        guard statfs(url.path, &filesystem) == 0 else { return nil }
        return availableByteCount(
            blocks: filesystem.f_bavail,
            blockSize: UInt64(filesystem.f_bsize)
        )
    }

    static func availableByteCount(blocks: UInt64, blockSize: UInt64) -> Int64? {
        let (bytes, overflow) = blocks.multipliedReportingOverflow(by: blockSize)
        guard !overflow, bytes <= UInt64(Int64.max) else { return nil }
        return Int64(bytes)
    }

    private enum ReservationDecision {
        case admitted(BootPayloadStorageReservation)
        case validateCommitted(BootPayloadStorageReservation, CommittedValidator)
        case evict(ChargeKey, Evictor)
        case denied
    }

    private static func addingWithoutOverflow(_ lhs: Int64, _ rhs: Int64) -> Int64 {
        let (sum, overflow) = lhs.addingReportingOverflow(rhs)
        return overflow ? Int64.max : sum
    }
}
