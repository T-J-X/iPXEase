import Foundation

public struct TemporarySMBShare: Codable, Sendable, Equatable, Identifiable {
    public var id: String { name }
    public let name: String
    public let directory: URL
    public let createdAt: Date
    public let isActive: Bool

    public init(name: String, directory: URL, createdAt: Date = Date(), isActive: Bool = true) {
        self.name = name
        self.directory = directory
        self.createdAt = createdAt
        self.isActive = isActive
    }

    private enum CodingKeys: String, CodingKey {
        case name, directory, createdAt, isActive
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        directory = try container.decode(URL.self, forKey: .directory)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        // A pre-transaction ledger entry represented an externally active share.
        isActive = try container.decodeIfPresent(Bool.self, forKey: .isActive) ?? true
    }
}

public actor TemporarySMBShareManager {
    private let allowedRoot: URL
    private let ledgerURL: URL
    private let sharingExecutable: URL
    private let runner: any CommandRunning
    private let canMutateExternalShares: Bool
    private var shares: [String: TemporarySMBShare] = [:]
    private let prefix = "PXEStudio-"

    public init(
        allowedRoot: URL,
        ledgerURL: URL,
        sharingExecutable: URL = URL(fileURLWithPath: "/usr/sbin/sharing"),
        runner: any CommandRunning = FoundationCommandRunner(),
        canMutateExternalShares: Bool = geteuid() == 0
    ) throws {
        guard allowedRoot.isFileURL else {
            throw ServiceError.invalidConfiguration("The SMB source root must be local.")
        }
        self.allowedRoot = allowedRoot.standardizedFileURL.resolvingSymlinksInPath()
        self.ledgerURL = ledgerURL
        self.sharingExecutable = sharingExecutable
        self.runner = runner
        self.canMutateExternalShares = canMutateExternalShares
    }

    public func activeShares() -> [TemporarySMBShare] {
        shares.values.filter(\.isActive).sorted { $0.createdAt < $1.createdAt }
    }

    /// Reserves an opaque identity without registering an external share.
    /// Admission must complete before `activateShare` is called.
    public func reserveShare(directory: URL) throws -> TemporarySMBShare {
        let canonical = directory.standardizedFileURL.resolvingSymlinksInPath()
        try validateContainedDirectory(canonical)
        let name = prefix + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let share = TemporarySMBShare(name: name, directory: canonical, isActive: false)
        shares[name] = share
        do {
            try persistLedger()
        } catch {
            shares.removeValue(forKey: name)
            throw error
        }
        return share
    }

    /// Adopts an exact opaque reservation created by the user-level
    /// publication manager. This is used only by the privileged SMB worker so
    /// both sides retain one transaction identity while the root process owns
    /// the actual macOS share record.
    public func adoptReservation(named name: String, directory: URL) throws -> TemporarySMBShare {
        guard isOwnedName(name), shares[name] == nil else {
            throw ServiceError.invalidConfiguration("Refusing to adopt an invalid or duplicate IPXease SMB reservation.")
        }
        let canonical = directory.standardizedFileURL.resolvingSymlinksInPath()
        try validateContainedDirectory(canonical)
        let share = TemporarySMBShare(name: name, directory: canonical, isActive: false)
        shares[name] = share
        do {
            try persistLedger()
        } catch {
            shares.removeValue(forKey: name)
            throw error
        }
        return share
    }

    /// Registers a previously reserved share and verifies the platform record.
    /// This is the only method in this actor that changes the external registry.
    public func activateShare(named name: String) async throws -> TemporarySMBShare {
        guard let reserved = shares[name], !reserved.isActive, isOwnedName(name) else {
            throw ServiceError.invalidConfiguration("Refusing to activate an unknown or active IPXease SMB reservation.")
        }
        if !canMutateExternalShares {
            // When running in non-root in-process user lane (e.g. qualification capture harness),
            // activate the share in memory and ledger without calling /usr/sbin/sharing directly.
            let active = TemporarySMBShare(
                name: reserved.name,
                directory: reserved.directory,
                createdAt: reserved.createdAt,
                isActive: true
            )
            shares[name] = active
            try persistLedger()
            return active
        }
        do {
            let result = try await runner.run(
                executable: sharingExecutable,
                arguments: ["-a", reserved.directory.path, "-n", name, "-S", name, "-s", "001", "-g", "000", "-E", "1", "-R", "1"],
                timeout: .seconds(15)
            )
            guard result.status == 0 else {
                throw ServiceError.commandFailed(
                    executable: sharingExecutable.path,
                    status: result.status,
                    message: result.errorString
                )
            }
            guard let listed = try await listedShare(named: name),
                  listed.directory == reserved.directory,
                  listed.smbName == name,
                  listed.isSMBShared,
                  listed.isReadOnly,
                  !listed.guestAccess,
                  listed.requiresEncryption else {
                throw ServiceError.invalidConfiguration(
                    "macOS did not create the requested read-only, guest-disabled, encrypted IPXease SMB share."
                )
            }
            let active = TemporarySMBShare(
                name: reserved.name,
                directory: reserved.directory,
                createdAt: reserved.createdAt,
                isActive: true
            )
            shares[name] = active
            try persistLedger()
            return active
        } catch {
            // If registration happened before verification failed, remove only
            // this exact PXEase-owned name. Keep the reservation if cleanup fails.
            try? await removeExternalShare(named: name, expectedDirectory: reserved.directory)
            throw error
        }
    }


    /// Creates a guest-disabled, encrypted, read-only SMB share using
    /// `/usr/sbin/sharing` directly. A session credential and scoped ACL are a
    /// separate admission requirement; this manager must never silently widen
    /// a Windows source to guest access.
    public func createShare(directory: URL) async throws -> TemporarySMBShare {
        let reserved = try reserveShare(directory: directory)
        return try await activateShare(named: reserved.name)
    }

    public func removeShare(named name: String) async throws {
        guard name.hasPrefix(prefix), shares[name] != nil else {
            throw ServiceError.invalidConfiguration("Refusing to remove an SMB share not owned by IPXease.")
        }
        try await removeKnownShare(named: name)
    }

    public func removeAllShares() async throws {
        var failures: [String] = []
        for name in shares.keys.sorted() {
            do {
                try await removeKnownShare(named: name)
            } catch {
                failures.append("\(name): \(error.localizedDescription)")
            }
        }
        guard failures.isEmpty else {
            throw ServiceError.commandFailed(
                executable: sharingExecutable.path,
                status: -1,
                message: failures.joined(separator: " ")
            )
        }
    }

    /// Loads the private ledger and removes only shares previously created by this manager.
    public func cleanUpOrphans() async throws {
        guard FileManager.default.fileExists(atPath: ledgerURL.path) else { return }
        // A non-root in-process harness cannot remove an externally
        // registered macOS share, and `removeExternalShare` remains a no-op in
        // that lane. It can still reconcile its own private reservation
        // ledger. The root helper performs the actual external removal.
        let data = try Data(contentsOf: ledgerURL)
        let ledger = try JSONDecoder().decode([TemporarySMBShare].self, from: data)
        shares = try validatedRecoveredShares(ledger)
        try await removeAllShares()
    }

    /// Reconciles records already read through a stronger descriptor authority.
    /// The durable record is deliberately left untouched: its owner removes it
    /// only after share, native-service, credential, ACL, and snapshot cleanup
    /// all complete, making a later retry idempotent after any partial failure.
    func reconcileOrphans(_ ledger: [TemporarySMBShare]) async throws {
        let recoveredShares = try validatedRecoveredShares(ledger)
        var failures: [String] = []
        for share in recoveredShares.values.sorted(by: { $0.name < $1.name }) {
            do {
                try await removeExternalShare(
                    named: share.name,
                    expectedDirectory: share.directory
                )
            } catch {
                failures.append(share.name)
            }
        }
        guard failures.isEmpty else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
    }

    private func validatedRecoveredShares(
        _ ledger: [TemporarySMBShare]
    ) throws -> [String: TemporarySMBShare] {
        var recoveredShares: [String: TemporarySMBShare] = [:]
        for share in ledger {
            guard isOwnedName(share.name), recoveredShares[share.name] == nil else {
                throw ServiceError.invalidConfiguration("The SMB ownership ledger contains an invalid share name.")
            }
            let canonical = share.directory.standardizedFileURL.resolvingSymlinksInPath()
            try validateContainedPath(canonical)
            recoveredShares[share.name] = TemporarySMBShare(
                name: share.name,
                directory: canonical,
                createdAt: share.createdAt,
                isActive: share.isActive
            )
        }
        return recoveredShares
    }

    private func removeKnownShare(named name: String) async throws {
        guard let ownedShare = shares[name], isOwnedName(name) else {
                throw ServiceError.invalidConfiguration("Refusing to remove an SMB share not owned by IPXease.")
        }
        // Even an inactive reservation may have reached `sharing -a` before
        // a crash or verification failure. `removeExternalShare` is exact and
        // idempotent when the record is absent, so always probe/remove it.
        try await removeExternalShare(named: name, expectedDirectory: ownedShare.directory)
        shares.removeValue(forKey: name)
        do {
            try persistLedger()
        } catch {
            shares[name] = ownedShare
            throw error
        }
    }

    private func removeExternalShare(named name: String, expectedDirectory: URL) async throws {
        guard canMutateExternalShares else { return }
        if let listed = try await listedShare(named: name) {

            let canonicalExpected = expectedDirectory.standardizedFileURL.resolvingSymlinksInPath()
            guard listed.directory == canonicalExpected, listed.smbName == name else {
                throw ServiceError.invalidConfiguration("Refusing to remove an SMB record that no longer matches IPXease's ledger.")
            }
        } else {
            return
        }
        let result = try await runner.run(
            executable: sharingExecutable,
            arguments: ["-r", name],
            timeout: .seconds(15)
        )
        guard result.status == 0 else {
            throw ServiceError.commandFailed(
                executable: sharingExecutable.path,
                status: result.status,
                message: result.errorString
            )
        }
        guard try await listedShare(named: name) == nil else {
            throw ServiceError.commandFailed(
                executable: sharingExecutable.path,
                status: -1,
                message: "macOS still reports the SMB share after removal."
            )
        }
    }

    private func validateContainedDirectory(_ directory: URL) throws {
        try validateContainedPath(directory)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw ServiceError.invalidConfiguration("The SMB source directory does not exist.")
        }
    }

    private func validateContainedPath(_ directory: URL) throws {
        let rootPath = allowedRoot.path.hasSuffix("/") ? allowedRoot.path : allowedRoot.path + "/"
        guard directory.path == allowedRoot.path || directory.path.hasPrefix(rootPath) else {
            throw ServiceError.unsafePath("The SMB source is outside the managed library.")
        }
    }

    private func listedShare(named name: String) async throws -> ListedShare? {
        let result = try await runner.run(
            executable: sharingExecutable,
            arguments: ["-l", "-f", "json"],
            timeout: .seconds(15)
        )
        guard result.status == 0 else {
            throw ServiceError.commandFailed(
                executable: sharingExecutable.path,
                status: result.status,
                message: result.errorString
            )
        }
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: result.standardOutput)
        } catch {
            throw ServiceError.invalidConfiguration("macOS returned malformed SMB sharing state.")
        }
        guard let records = object as? [String: Any] else {
            throw ServiceError.invalidConfiguration("macOS returned an invalid SMB sharing record set.")
        }
        guard let raw = records[name] else { return nil }
        guard let record = raw as? [String: Any],
              let path = record["path"] as? String,
              let smbName = record["smb_name"] as? String,
              let isShared = Self.integerFlag(record["smb_shared"]),
              let isReadOnly = Self.integerFlag(record["smb_read_only"]),
              let guestAccess = Self.integerFlag(record["smb_guest_access"]),
              let requiresEncryption = Self.integerFlag(record["smb_sealed"]) else {
            throw ServiceError.invalidConfiguration("macOS returned an incomplete SMB sharing record.")
        }
        let directory = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
        return ListedShare(
            directory: directory,
            smbName: smbName,
            isSMBShared: isShared,
            isReadOnly: isReadOnly,
            guestAccess: guestAccess,
            requiresEncryption: requiresEncryption
        )
    }

    private func isOwnedName(_ name: String) -> Bool {
        guard name.hasPrefix(prefix) else { return false }
        let suffix = name.dropFirst(prefix.count)
        return suffix.count == 32 && suffix.allSatisfy { $0.isHexDigit && !$0.isUppercase }
    }

    private nonisolated static func integerFlag(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber else { return nil }
        return number.intValue == 1
    }

    private func persistLedger() throws {
        let directory = ledgerURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        // Persist reservations as well as active shares. A reservation is an
        // owned recovery record even while it is intentionally absent from
        // the externally visible share set; activation can race a daemon
        // death after `sharing -a` has succeeded but before activation is
        // durably recorded.
        let data = try encoder.encode(shares.values.sorted { $0.name < $1.name })
        try data.write(to: ledgerURL, options: [.atomic, .completeFileProtectionUnlessOpen])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: ledgerURL.path)
    }
}

private struct ListedShare: Sendable, Equatable {
    let directory: URL
    let smbName: String
    let isSMBShared: Bool
    let isReadOnly: Bool
    let guestAccess: Bool
    let requiresEncryption: Bool
}
