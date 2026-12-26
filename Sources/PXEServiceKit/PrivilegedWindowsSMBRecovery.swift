import Darwin
import Foundation
import PXECore

enum WindowsSMBVerificationBootSession {
    /// Kernel boot identity survives helper/userspace restarts; an unknown
    /// worker cannot survive a genuinely different kernel boot session.
    static func current() throws -> UUID {
        var bytes = [CChar](repeating: 0, count: 64)
        var size = bytes.count
        let status = bytes.withUnsafeMutableBufferPointer { buffer in
            sysctlbyname("kern.bootsessionuuid", buffer.baseAddress, &size, nil, 0)
        }
        guard status == 0, size == 37, bytes[36] == 0,
              let value = UUID(uuidString: String(decoding: bytes.prefix(36).map { UInt8(bitPattern: $0) }, as: UTF8.self)),
              value != PXECoreContractIdentifiers.zeroUUID else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        return value
    }
}

struct PrivilegedWindowsSMBVerificationAttemptRecord: Codable, Equatable, Sendable {
    static let schemaVersion = 1
    let version: Int
    let sessionID: UUID
    let attemptID: UUID
    let ownerUserID: UInt32
    let bootSessionID: UUID

    init(sessionID: UUID, attemptID: UUID, ownerUserID: UInt32, bootSessionID: UUID) throws {
        version = Self.schemaVersion
        self.sessionID = sessionID
        self.attemptID = attemptID
        self.ownerUserID = ownerUserID
        self.bootSessionID = bootSessionID
        try validate()
    }

    var filename: String { "\(sessionID.uuidString).verification-attempt.json" }
    var workerFilename: String { "\(sessionID.uuidString).verification-worker.json" }

    func validate() throws {
        guard version == Self.schemaVersion, ownerUserID > 0,
              sessionID != PXECoreContractIdentifiers.zeroUUID,
              attemptID != PXECoreContractIdentifiers.zeroUUID,
              bootSessionID != PXECoreContractIdentifiers.zeroUUID else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
    }

    func requireWorkerExit(
        receipt: PrivilegedWindowsSMBVerificationWorkerReceipt?,
        currentBootSessionID: UUID,
        inspect: ((Int32) throws -> WindowsSMBVerificationWorkerIdentity?)? = nil
    ) throws {
        try validate()
        guard currentBootSessionID != PXECoreContractIdentifiers.zeroUUID else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        if let receipt {
            try receipt.validate()
            guard receipt.attempt == self else {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
        }
        if currentBootSessionID != bootSessionID { return }
        guard let receipt else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        if let inspect { try receipt.worker.requireExited(inspect: inspect) }
        else { try receipt.worker.requireExited() }
    }
}

struct PrivilegedWindowsSMBVerificationWorkerReceipt: Codable, Equatable, Sendable {
    static let schemaVersion = 1
    let version: Int
    let attempt: PrivilegedWindowsSMBVerificationAttemptRecord
    let worker: WindowsSMBVerificationWorkerIdentity

    init(attempt: PrivilegedWindowsSMBVerificationAttemptRecord, worker: WindowsSMBVerificationWorkerIdentity) throws {
        version = Self.schemaVersion
        self.attempt = attempt
        self.worker = worker
        try validate()
    }

    func validate() throws {
        guard version == Self.schemaVersion else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
        try attempt.validate()
        try worker.validate(ownerUserID: attempt.ownerUserID)
    }
}


struct PrivilegedWindowsSMBServiceRecoveryRecord: Codable, Equatable, Sendable {
    static let schemaVersion = 1

    let version: Int
    let sessionID: UUID
    let ownerUserID: UInt32
    let initialSnapshot: MacOSSMBServiceSnapshot

    init(
        sessionID: UUID,
        ownerUserID: UInt32,
        initialSnapshot: MacOSSMBServiceSnapshot
    ) throws {
        self.version = Self.schemaVersion
        self.sessionID = sessionID
        self.ownerUserID = ownerUserID
        self.initialSnapshot = initialSnapshot
        try validate()
    }

    func validate() throws {
        guard version == Self.schemaVersion,
              sessionID != PXECoreContractIdentifiers.zeroUUID,
              ownerUserID > 0 else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
    }
}

struct PrivilegedWindowsSMBRecoveredSession: @unchecked Sendable {
    let sessionID: UUID
    let ownerUserID: UInt32?
    let sessionDirectory: PrivilegedWindowsSMBDirectoryHandle?
    let shareLedgerName: String?
    let shares: [TemporarySMBShare]
    let serviceLedgerName: String?
    let serviceRecord: PrivilegedWindowsSMBServiceRecoveryRecord?
    let verificationMountPoint: URL?
    let verificationAttempt: PrivilegedWindowsSMBVerificationAttemptRecord?
    let verificationWorkerReceipt: PrivilegedWindowsSMBVerificationWorkerReceipt?

    func requireVerificationWorkerExit(
        currentBootSessionID: UUID,
        inspect: ((Int32) throws -> WindowsSMBVerificationWorkerIdentity?)? = nil
    ) throws {
        guard let verificationAttempt else {
            guard verificationWorkerReceipt == nil else {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            return
        }
        try verificationAttempt.requireWorkerExit(
            receipt: verificationWorkerReceipt, currentBootSessionID: currentBootSessionID, inspect: inspect
        )
    }
}

struct PrivilegedWindowsSMBRecoverySnapshot: @unchecked Sendable {
    let sessions: [PrivilegedWindowsSMBRecoveredSession]
    let ownerDirectories: [PrivilegedWindowsSMBDirectoryHandle]
}

/// Descriptor-authoritative view of the complete protected-SMB recovery tree.
/// The scan rejects every unexpected durable entry and retains opened handles
/// for race-safe cleanup. Verification mount ownership is checked immediately
/// after detach exposes the underlying mount-point directory again.
final class PrivilegedWindowsSMBRecoveryLayout: @unchecked Sendable {
    static let maximumOwnerCount = 64
    static let maximumSessionCount = 128
    // At most one active verification contributes two immutable companions.
    static let maximumStateFileCount = 258
    static let maximumLedgerByteCount = 64 * 1_024
    static let maximumServiceRecordByteCount = 16 * 1_024
    static let maximumSnapshotEntryCount = 65_536
    static let maximumSnapshotDepth = 64

    let runtimeDirectory: PrivilegedWindowsSMBDirectoryHandle
    let stateDirectory: PrivilegedWindowsSMBDirectoryHandle
    let verificationDirectory: PrivilegedWindowsSMBDirectoryHandle

    private let privilegedOwnerID: uid_t
    private let privilegedGroupID: gid_t

    private init(
        runtimeDirectory: PrivilegedWindowsSMBDirectoryHandle,
        stateDirectory: PrivilegedWindowsSMBDirectoryHandle,
        verificationDirectory: PrivilegedWindowsSMBDirectoryHandle,
        privilegedOwnerID: uid_t,
        privilegedGroupID: gid_t
    ) {
        self.runtimeDirectory = runtimeDirectory
        self.stateDirectory = stateDirectory
        self.verificationDirectory = verificationDirectory
        self.privilegedOwnerID = privilegedOwnerID
        self.privilegedGroupID = privilegedGroupID
    }

    static func openSystem() throws -> PrivilegedWindowsSMBRecoveryLayout {
        try open(
            in: PrivilegedWindowsSMBDirectoryAuthority.openSystemPXEaseRoot(),
            privilegedOwnerID: 0,
            privilegedGroupID: 0
        )
    }

    static func open(
        in pxeRoot: PrivilegedWindowsSMBDirectoryHandle,
        privilegedOwnerID: uid_t,
        privilegedGroupID: gid_t
    ) throws -> PrivilegedWindowsSMBRecoveryLayout {
        let runtime = try pxeRoot.openOrCreateSecureDirectory(
            named: "WindowsSMB",
            ownerID: privilegedOwnerID,
            groupID: privilegedGroupID,
            permissions: mode_t(0o711)
        )
        let state = try runtime.openOrCreateSecureDirectory(
            named: ".state",
            ownerID: privilegedOwnerID,
            groupID: privilegedGroupID,
            permissions: mode_t(0o700)
        )
        let verification = try pxeRoot.openOrCreateSecureDirectory(
            named: "WindowsSMB-Verify",
            ownerID: privilegedOwnerID,
            groupID: privilegedGroupID,
            permissions: mode_t(0o711)
        )
        return PrivilegedWindowsSMBRecoveryLayout(
            runtimeDirectory: runtime,
            stateDirectory: state,
            verificationDirectory: verification,
            privilegedOwnerID: privilegedOwnerID,
            privilegedGroupID: privilegedGroupID
        )
    }

    func validatePathAuthority() throws {
        try runtimeDirectory.validatePathIdentity()
        try stateDirectory.validatePathIdentity()
        try verificationDirectory.validatePathIdentity()
    }

    func scan() throws -> PrivilegedWindowsSMBRecoverySnapshot {
        try validatePathAuthority()

        let state = try scanStateFiles()
        let runtime = try scanRuntimeDirectories()
        let verification = try scanVerificationDirectories()
        let sessionIDs = Set(state.shareLedgers.keys)
            .union(state.serviceRecords.keys)
            .union(state.verificationAttempts.keys)
            .union(state.verificationWorkerReceipts.keys)
            .union(runtime.sessions.keys)
            .union(verification.keys)
        guard sessionIDs.count <= Self.maximumSessionCount,
              state.serviceRecords.count <= 1,
              state.verificationAttempts.count <= 1,
              state.verificationWorkerReceipts.count <= 1 else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }

        var recovered: [PrivilegedWindowsSMBRecoveredSession] = []
        for sessionID in sessionIDs.sorted(by: { $0.uuidString < $1.uuidString }) {
            let runtimeSession = runtime.sessions[sessionID]
            let shareLedger = state.shareLedgers[sessionID]
            let serviceLedger = state.serviceRecords[sessionID]
            let verificationSession = verification[sessionID]
            let attempt = state.verificationAttempts[sessionID]
            let workerReceipt = state.verificationWorkerReceipts[sessionID]
            if let workerReceipt {
                guard attempt == workerReceipt.attempt else {
                    throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
                }
            }
            var owners: Set<UInt32> = []
            if let owner = runtimeSession?.ownerUserID { owners.insert(owner) }
            if let owner = shareLedger?.ownerUserID { owners.insert(owner) }
            if let owner = serviceLedger?.record.ownerUserID { owners.insert(owner) }
            if let owner = attempt?.ownerUserID { owners.insert(owner) }
            guard owners.count <= 1 else {
                throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
            }
            let ownerUserID = owners.first
            guard verificationSession == nil || ownerUserID != nil else {
                throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
            }
            if let serviceLedger {
                guard serviceLedger.record.sessionID == sessionID else {
                    throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
                }
            }
            if let shareLedger, let ownerUserID {
                try validate(
                    shares: shareLedger.shares,
                    sessionID: sessionID,
                    ownerUserID: ownerUserID
                )
            } else if shareLedger?.shares.isEmpty == false {
                throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
            }
            recovered.append(PrivilegedWindowsSMBRecoveredSession(
                sessionID: sessionID,
                ownerUserID: ownerUserID,
                sessionDirectory: runtimeSession?.sessionDirectory,
                shareLedgerName: shareLedger?.name,
                shares: shareLedger?.shares ?? [],
                serviceLedgerName: serviceLedger?.name,
                serviceRecord: serviceLedger?.record,
                verificationMountPoint: verificationSession == nil
                    ? nil
                    : verificationDirectory.url.appendingPathComponent(
                        sessionID.uuidString,
                        isDirectory: true
                    ),
                verificationAttempt: attempt,
                verificationWorkerReceipt: workerReceipt
            ))
        }
        try validatePathAuthority()
        return PrivilegedWindowsSMBRecoverySnapshot(
            sessions: recovered,
            ownerDirectories: runtime.ownerDirectories.values.sorted {
                $0.url.lastPathComponent < $1.url.lastPathComponent
            }
        )
    }

    func removeRecoveredState(
        _ snapshot: PrivilegedWindowsSMBRecoverySnapshot,
        verificationBootSessionID: UUID? = nil,
        inspectVerificationWorker: ((Int32) throws -> WindowsSMBVerificationWorkerIdentity?)? = nil
    ) throws {
        try validatePathAuthority()
        if snapshot.sessions.contains(where: { $0.verificationAttempt != nil }) {
            let bootSessionID: UUID
            if let verificationBootSessionID { bootSessionID = verificationBootSessionID }
            else { bootSessionID = try WindowsSMBVerificationBootSession.current() }
            for session in snapshot.sessions {
                try session.requireVerificationWorkerExit(
                    currentBootSessionID: bootSessionID, inspect: inspectVerificationWorker
                )
            }
        }
        for session in snapshot.sessions {
            try session.sessionDirectory?.removeRecursively(
                maximumEntryCount: Self.maximumSnapshotEntryCount,
                maximumDepth: Self.maximumSnapshotDepth
            )
        }
        for session in snapshot.sessions {
            if let name = session.shareLedgerName {
                try stateDirectory.removeRegularFileIfPresent(
                    named: name,
                    expectedOwnerID: privilegedOwnerID,
                    expectedGroupID: privilegedGroupID,
                    expectedPermissions: mode_t(0o600)
                )
            }
        }
        for session in snapshot.sessions {
            if let name = session.serviceLedgerName {
                try stateDirectory.removeRegularFileIfPresent(
                    named: name,
                    expectedOwnerID: privilegedOwnerID,
                    expectedGroupID: privilegedGroupID,
                    expectedPermissions: mode_t(0o600)
                )
            }
        }
        for session in snapshot.sessions {
            if let attempt = session.verificationAttempt {
                try PrivilegedWindowsSMBVerificationJournal.removeAfterCleanup(
                    attempt, expectedReceipt: session.verificationWorkerReceipt, in: stateDirectory,
                    ownerID: privilegedOwnerID, groupID: privilegedGroupID
                )
            }
        }
        for ownerDirectory in snapshot.ownerDirectories.reversed() {
            try ownerDirectory.removeEmptyDirectory()
        }
        try validatePathAuthority()
    }

    func removeVerificationDirectory(
        sessionID: UUID,
        ownerUserID: UInt32
    ) throws {
        guard let account = getpwuid(uid_t(ownerUserID)) else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
        try validatePathAuthority()
        let directory = try verificationDirectory.openExistingDirectory(
            named: sessionID.uuidString,
            expectedOwnerID: uid_t(ownerUserID),
            expectedGroupID: account.pointee.pw_gid,
            expectedPermissions: mode_t(0o700)
        )
        try directory.removeEmptyDirectory()
        try validatePathAuthority()
    }

    private struct ShareLedger {
        let name: String
        let ownerUserID: UInt32?
        let shares: [TemporarySMBShare]
    }

    private struct ServiceLedger {
        let name: String
        let record: PrivilegedWindowsSMBServiceRecoveryRecord
    }

    private struct StateFiles {
        var shareLedgers: [UUID: ShareLedger] = [:]
        var serviceRecords: [UUID: ServiceLedger] = [:]
        var verificationAttempts: [UUID: PrivilegedWindowsSMBVerificationAttemptRecord] = [:]
        var verificationWorkerReceipts: [UUID: PrivilegedWindowsSMBVerificationWorkerReceipt] = [:]
    }

    private struct RuntimeSession {
        let ownerUserID: UInt32
        let sessionDirectory: PrivilegedWindowsSMBDirectoryHandle
    }

    private struct RuntimeDirectories {
        var ownerDirectories: [UInt32: PrivilegedWindowsSMBDirectoryHandle] = [:]
        var sessions: [UUID: RuntimeSession] = [:]
    }

    private struct VerificationSession {}

    private func scanStateFiles() throws -> StateFiles {
        let entries = try stateDirectory.entries(maximumCount: Self.maximumStateFileCount)
        var result = StateFiles()
        for entry in entries {
            guard entry.isRegularFile,
                  entry.ownerID == privilegedOwnerID,
                  entry.groupID == privilegedGroupID,
                  entry.permissions == mode_t(0o600),
                  entry.linkCount == 1 else {
                throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
            }
            if let sessionID = try parseLedgerSessionID(entry.name, suffix: ".verification-attempt.json") {
                guard result.verificationAttempts[sessionID] == nil,
                      let record = try PrivilegedWindowsSMBVerificationJournal.readAttempt(
                        sessionID: sessionID, in: stateDirectory,
                        ownerID: privilegedOwnerID, groupID: privilegedGroupID
                      ) else { throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent }
                result.verificationAttempts[sessionID] = record
            } else if let sessionID = try parseLedgerSessionID(entry.name, suffix: ".verification-worker.json") {
                guard result.verificationWorkerReceipts[sessionID] == nil,
                      let receipt = try PrivilegedWindowsSMBVerificationJournal.readWorker(
                        sessionID: sessionID, in: stateDirectory,
                        ownerID: privilegedOwnerID, groupID: privilegedGroupID
                      ) else { throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent }
                result.verificationWorkerReceipts[sessionID] = receipt
            } else if let sessionID = try parseLedgerSessionID(entry.name, suffix: ".smbd.json") {
                guard result.serviceRecords[sessionID] == nil,
                      let data = try stateDirectory.readRegularFileIfPresent(
                          named: entry.name,
                          expectedOwnerID: privilegedOwnerID,
                          expectedGroupID: privilegedGroupID,
                          expectedPermissions: mode_t(0o600),
                          maximumByteCount: Self.maximumServiceRecordByteCount
                      ) else {
                    throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
                }
                let record = try JSONDecoder().decode(
                    PrivilegedWindowsSMBServiceRecoveryRecord.self,
                    from: data
                )
                try record.validate()
                guard record.sessionID == sessionID else {
                    throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
                }
                result.serviceRecords[sessionID] = ServiceLedger(
                    name: entry.name,
                    record: record
                )
            } else if let sessionID = try parseLedgerSessionID(entry.name, suffix: ".json") {
                guard result.shareLedgers[sessionID] == nil,
                      let data = try stateDirectory.readRegularFileIfPresent(
                          named: entry.name,
                          expectedOwnerID: privilegedOwnerID,
                          expectedGroupID: privilegedGroupID,
                          expectedPermissions: mode_t(0o600),
                          maximumByteCount: Self.maximumLedgerByteCount
                      ) else {
                    throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
                }
                let shares = try JSONDecoder().decode([TemporarySMBShare].self, from: data)
                guard shares.count <= 1 else {
                    throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
                }
                let ownerUserID = try shares.first.map {
                    try ownerUserID(from: $0.directory, sessionID: sessionID)
                }
                result.shareLedgers[sessionID] = ShareLedger(
                    name: entry.name,
                    ownerUserID: ownerUserID,
                    shares: shares
                )
            } else {
                throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
            }
        }
        return result
    }

    private func scanRuntimeDirectories() throws -> RuntimeDirectories {
        let entries = try runtimeDirectory.entries(
            maximumCount: Self.maximumOwnerCount + 1
        )
        var result = RuntimeDirectories()
        for entry in entries {
            if entry.name == ".state" {
                guard entry.isDirectory,
                      entry.ownerID == privilegedOwnerID,
                      entry.groupID == privilegedGroupID,
                      entry.permissions == mode_t(0o700),
                      entry.linkCount >= 1 else {
                    throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
                }
                continue
            }
            let ownerUserID = try parseOwnerUserID(entry.name)
            guard result.ownerDirectories[ownerUserID] == nil else {
                throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
            }
            let ownerDirectory = try runtimeDirectory.openExistingDirectory(
                named: entry.name,
                expectedOwnerID: privilegedOwnerID,
                expectedGroupID: privilegedGroupID,
                expectedPermissions: mode_t(0o711)
            )
            result.ownerDirectories[ownerUserID] = ownerDirectory
            let sessionEntries = try ownerDirectory.entries(
                maximumCount: Self.maximumSessionCount
            )
            for sessionEntry in sessionEntries {
                let sessionID = try parseCanonicalUUID(sessionEntry.name)
                guard result.sessions[sessionID] == nil else {
                    throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
                }
                let sessionDirectory = try ownerDirectory.openExistingDirectory(
                    named: sessionEntry.name,
                    expectedOwnerID: privilegedOwnerID,
                    expectedGroupID: privilegedGroupID,
                    expectedPermissions: mode_t(0o700)
                )
                result.sessions[sessionID] = RuntimeSession(
                    ownerUserID: ownerUserID,
                    sessionDirectory: sessionDirectory
                )
            }
        }
        guard result.sessions.count <= Self.maximumSessionCount else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
        return result
    }

    private func scanVerificationDirectories() throws -> [UUID: VerificationSession] {
        let entries = try verificationDirectory.entries(
            maximumCount: Self.maximumSessionCount
        )
        var result: [UUID: VerificationSession] = [:]
        for entry in entries {
            let sessionID = try parseCanonicalUUID(entry.name)
            guard result[sessionID] == nil,
                  entry.isDirectory,
                  entry.linkCount >= 1 else {
                throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
            }
            result[sessionID] = VerificationSession()
        }
        return result
    }

    private func validate(
        shares: [TemporarySMBShare],
        sessionID: UUID,
        ownerUserID: UInt32
    ) throws {
        guard shares.count <= 1 else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
        for share in shares {
            let prefix = "PXEStudio-"
            let suffix = share.name.dropFirst(prefix.count)
            let expectedDirectory = runtimeDirectory.url
                .appendingPathComponent(String(ownerUserID), isDirectory: true)
                .appendingPathComponent(sessionID.uuidString, isDirectory: true)
                .standardizedFileURL
            guard share.name.hasPrefix(prefix),
                  suffix.count == 32,
                  suffix.allSatisfy({ $0.isHexDigit && !$0.isUppercase }),
                  share.directory.isFileURL,
                  share.directory.standardizedFileURL == expectedDirectory,
                  share.createdAt > Date(timeIntervalSince1970: 0) else {
                throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
            }
        }
    }

    private func ownerUserID(from directory: URL, sessionID: UUID) throws -> UInt32 {
        let standardized = directory.standardizedFileURL
        let rootPath = runtimeDirectory.url.path + "/"
        guard directory.isFileURL,
              standardized.path.hasPrefix(rootPath) else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
        let relative = standardized.path.dropFirst(rootPath.count).split(separator: "/")
        guard relative.count == 2,
              String(relative[1]) == sessionID.uuidString else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
        return try parseOwnerUserID(String(relative[0]))
    }

    private func parseOwnerUserID(_ value: String) throws -> UInt32 {
        guard let ownerUserID = UInt32(value),
              ownerUserID > 0,
              String(ownerUserID) == value else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
        return ownerUserID
    }

    private func parseCanonicalUUID(_ value: String) throws -> UUID {
        guard let sessionID = UUID(uuidString: value),
              sessionID != PXECoreContractIdentifiers.zeroUUID,
              sessionID.uuidString == value else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
        return sessionID
    }

    private func parseLedgerSessionID(_ name: String, suffix: String) throws -> UUID? {
        guard name.hasSuffix(suffix) else { return nil }
        return try parseCanonicalUUID(String(name.dropLast(suffix.count)))
    }
}

extension PrivilegedWindowsSMBRuntimeDirectories {
    var serviceRecoveryLedgerName: String {
        "\(sessionDirectory.url.lastPathComponent).smbd.json"
    }

    func persistServiceRecovery(
        _ record: PrivilegedWindowsSMBServiceRecoveryRecord
    ) throws {
        guard record.sessionID.uuidString == sessionDirectory.url.lastPathComponent else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(record)
        try stateDirectory.createExclusiveRegularFile(
            named: serviceRecoveryLedgerName,
            data: data,
            ownerID: privilegedOwnerID,
            groupID: privilegedGroupID,
            permissions: mode_t(0o600),
            maximumByteCount: PrivilegedWindowsSMBRecoveryLayout.maximumServiceRecordByteCount
        )
    }

    func removeServiceRecoveryIfPresent() throws {
        try stateDirectory.removeRegularFileIfPresent(
            named: serviceRecoveryLedgerName,
            expectedOwnerID: privilegedOwnerID,
            expectedGroupID: privilegedGroupID,
            expectedPermissions: mode_t(0o600)
        )
    }
}

enum PrivilegedWindowsSMBVerificationJournal {
    static let maximumRecordBytes = 16 * 1_024

    static func readAttempt(
        sessionID: UUID, in directory: PrivilegedWindowsSMBDirectoryHandle,
        ownerID: uid_t, groupID: gid_t
    ) throws -> PrivilegedWindowsSMBVerificationAttemptRecord? {
        guard let data = try directory.readRegularFileIfPresent(
            named: "\(sessionID.uuidString).verification-attempt.json",
            expectedOwnerID: ownerID, expectedGroupID: groupID,
            expectedPermissions: mode_t(0o600), maximumByteCount: maximumRecordBytes,
            nonBlocking: true
        ) else { return nil }
        let record = try JSONDecoder().decode(PrivilegedWindowsSMBVerificationAttemptRecord.self, from: data)
        try record.validate()
        guard record.sessionID == sessionID else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
        return record
    }

    static func readWorker(
        sessionID: UUID, in directory: PrivilegedWindowsSMBDirectoryHandle,
        ownerID: uid_t, groupID: gid_t
    ) throws -> PrivilegedWindowsSMBVerificationWorkerReceipt? {
        guard let data = try directory.readRegularFileIfPresent(
            named: "\(sessionID.uuidString).verification-worker.json",
            expectedOwnerID: ownerID, expectedGroupID: groupID,
            expectedPermissions: mode_t(0o600), maximumByteCount: maximumRecordBytes,
            nonBlocking: true
        ) else { return nil }
        let receipt = try JSONDecoder().decode(PrivilegedWindowsSMBVerificationWorkerReceipt.self, from: data)
        try receipt.validate()
        guard receipt.attempt.sessionID == sessionID else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
        return receipt
    }

    /// Caller has proved physical exit and exact verification mount cleanup.
    /// Root-owned companions must still match this exact attempt, not a newer
    /// preparation. Receipt removal precedes marker removal; a crash in between
    /// conservatively retains unknown-worker ownership rather than losing it.
    static func removeAfterCleanup(
        _ record: PrivilegedWindowsSMBVerificationAttemptRecord,
        expectedReceipt: PrivilegedWindowsSMBVerificationWorkerReceipt? = nil,
        in directory: PrivilegedWindowsSMBDirectoryHandle,
        ownerID: uid_t, groupID: gid_t
    ) throws {
        try record.validate()
        if let actual = try readAttempt(sessionID: record.sessionID, in: directory, ownerID: ownerID, groupID: groupID) {
            guard actual == record else { throw PrivilegedWindowsSMBDirectoryFailure.pathReplaced }
        }
        if let actual = try readWorker(sessionID: record.sessionID, in: directory, ownerID: ownerID, groupID: groupID) {
            guard actual == expectedReceipt, actual.attempt == record else {
                throw PrivilegedWindowsSMBDirectoryFailure.pathReplaced
            }
        }
        try directory.removeRegularFileIfPresent(
            named: record.workerFilename, expectedOwnerID: ownerID,
            expectedGroupID: groupID, expectedPermissions: mode_t(0o600)
        )
        try directory.removeRegularFileIfPresent(
            named: record.filename, expectedOwnerID: ownerID,
            expectedGroupID: groupID, expectedPermissions: mode_t(0o600)
        )
    }
}

extension PrivilegedWindowsSMBRuntimeDirectories {
    private var verificationSessionID: UUID {
        get throws {
            guard let id = UUID(uuidString: sessionDirectory.url.lastPathComponent),
                  id.uuidString == sessionDirectory.url.lastPathComponent else {
                throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
            }
            return id
        }
    }

    func persistVerificationAttempt(_ record: PrivilegedWindowsSMBVerificationAttemptRecord) throws {
        try record.validate()
        guard record.sessionID == (try verificationSessionID),
              String(record.ownerUserID) == ownerDirectory.url.lastPathComponent else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
        try validatePathAuthority()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try stateDirectory.createExclusiveRegularFile(
            named: record.filename, data: encoder.encode(record),
            ownerID: privilegedOwnerID, groupID: privilegedGroupID,
            permissions: mode_t(0o600), maximumByteCount: PrivilegedWindowsSMBVerificationJournal.maximumRecordBytes
        )
    }

    func persistVerificationWorkerReceipt(_ receipt: PrivilegedWindowsSMBVerificationWorkerReceipt) throws {
        try receipt.validate()
        guard receipt.attempt.sessionID == (try verificationSessionID),
              try PrivilegedWindowsSMBVerificationJournal.readAttempt(
                sessionID: receipt.attempt.sessionID, in: stateDirectory,
                ownerID: privilegedOwnerID, groupID: privilegedGroupID
              ) == receipt.attempt else {
            throw PrivilegedWindowsSMBDirectoryFailure.pathReplaced
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try stateDirectory.createExclusiveRegularFile(
            named: receipt.attempt.workerFilename, data: encoder.encode(receipt),
            ownerID: privilegedOwnerID, groupID: privilegedGroupID,
            permissions: mode_t(0o600), maximumByteCount: PrivilegedWindowsSMBVerificationJournal.maximumRecordBytes
        )
    }

    func removeVerificationAttemptAfterCleanup(
        _ record: PrivilegedWindowsSMBVerificationAttemptRecord,
        receipt: PrivilegedWindowsSMBVerificationWorkerReceipt? = nil
    ) throws {
        guard record.sessionID == (try verificationSessionID) else {
            throw PrivilegedWindowsSMBDirectoryFailure.pathReplaced
        }
        try validatePathAuthority()
        try PrivilegedWindowsSMBVerificationJournal.removeAfterCleanup(
            record, expectedReceipt: receipt, in: stateDirectory,
            ownerID: privilegedOwnerID, groupID: privilegedGroupID
        )
    }

    func hasVerificationAttempt() throws -> Bool {
        let id = try verificationSessionID
        let attempt = try PrivilegedWindowsSMBVerificationJournal.readAttempt(
            sessionID: id, in: stateDirectory, ownerID: privilegedOwnerID, groupID: privilegedGroupID
        )
        let worker = try PrivilegedWindowsSMBVerificationJournal.readWorker(
            sessionID: id, in: stateDirectory, ownerID: privilegedOwnerID, groupID: privilegedGroupID
        )
        return attempt != nil || worker != nil
    }
}
