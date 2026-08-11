import Foundation

public struct TemporarySMBShare: Codable, Sendable, Equatable, Identifiable {
    public var id: String { name }
    public let name: String
    public let directory: URL
    public let createdAt: Date

    public init(name: String, directory: URL, createdAt: Date = Date()) {
        self.name = name
        self.directory = directory
        self.createdAt = createdAt
    }
}

public actor TemporarySMBShareManager {
    private let allowedRoot: URL
    private let ledgerURL: URL
    private let sharingExecutable: URL
    private let runner: any CommandRunning
    private var shares: [String: TemporarySMBShare] = [:]
    private let prefix = "PXEStudio-"

    public init(
        allowedRoot: URL,
        ledgerURL: URL,
        sharingExecutable: URL = URL(fileURLWithPath: "/usr/sbin/sharing"),
        runner: any CommandRunning = FoundationCommandRunner()
    ) throws {
        guard allowedRoot.isFileURL else {
            throw ServiceError.invalidConfiguration("The SMB source root must be local.")
        }
        self.allowedRoot = allowedRoot.standardizedFileURL.resolvingSymlinksInPath()
        self.ledgerURL = ledgerURL
        self.sharingExecutable = sharingExecutable
        self.runner = runner
    }

    public func activeShares() -> [TemporarySMBShare] {
        shares.values.sorted { $0.createdAt < $1.createdAt }
    }

    /// Creates a guest-disabled, encrypted, read-only SMB share using
    /// `/usr/sbin/sharing` directly. A session credential and scoped ACL are a
    /// separate admission requirement; this manager must never silently widen
    /// a Windows source to guest access.
    public func createShare(directory: URL) async throws -> TemporarySMBShare {
        let canonical = directory.standardizedFileURL.resolvingSymlinksInPath()
        try validateContainedDirectory(canonical)
        let name = prefix + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let share = TemporarySMBShare(name: name, directory: canonical)
        // Persist provisional ownership before changing the system registry. If
        // the helper is SIGKILLed after `sharing -a`, startup cleanup can still
        // identify and remove exactly this opaque record.
        shares[name] = share
        do {
            try persistLedger()
        } catch {
            shares.removeValue(forKey: name)
            throw error
        }

        do {
            let result = try await runner.run(
                executable: sharingExecutable,
                arguments: ["-a", canonical.path, "-n", name, "-S", name, "-s", "001", "-g", "000", "-E", "1", "-R", "1"],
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
                  listed.directory == canonical,
                  listed.smbName == name,
                  listed.isSMBShared,
                  listed.isReadOnly else {
                throw ServiceError.invalidConfiguration("macOS did not create the requested read-only PXEase SMB share.")
            }
        } catch {
            do {
                try await removeExternalShare(named: name, expectedDirectory: canonical)
                shares.removeValue(forKey: name)
                do {
                    try persistLedger()
                } catch {
                    // Restore the in-memory record; the durable provisional record
                    // remains useful for a later cleanup retry.
                    shares[name] = share
                    throw error
                }
            } catch let rollbackError {
                throw ServiceError.commandFailed(
                    executable: sharingExecutable.path,
                    status: -1,
                    message: "Share verification failed: \(error.localizedDescription). Rollback failed: \(rollbackError.localizedDescription)"
                )
            }
            throw error
        }
        return share
    }

    public func removeShare(named name: String) async throws {
        guard name.hasPrefix(prefix), shares[name] != nil else {
            throw ServiceError.invalidConfiguration("Refusing to remove an SMB share not owned by PXEase.")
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
        let data = try Data(contentsOf: ledgerURL)
        let ledger = try JSONDecoder().decode([TemporarySMBShare].self, from: data)
        var recoveredShares: [String: TemporarySMBShare] = [:]
        for share in ledger {
            guard isOwnedName(share.name) else {
                throw ServiceError.invalidConfiguration("The SMB ownership ledger contains an invalid share name.")
            }
            let canonical = share.directory.standardizedFileURL.resolvingSymlinksInPath()
            try validateContainedPath(canonical)
            recoveredShares[share.name] = TemporarySMBShare(
                name: share.name,
                directory: canonical,
                createdAt: share.createdAt
            )
        }
        shares = recoveredShares
        try await removeAllShares()
    }

    private func removeKnownShare(named name: String) async throws {
        guard let ownedShare = shares[name], isOwnedName(name) else {
                throw ServiceError.invalidConfiguration("Refusing to remove an SMB share not owned by PXEase.")
        }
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
        if let listed = try await listedShare(named: name) {
            let canonicalExpected = expectedDirectory.standardizedFileURL.resolvingSymlinksInPath()
            guard listed.directory == canonicalExpected, listed.smbName == name else {
                throw ServiceError.invalidConfiguration("Refusing to remove an SMB record that no longer matches PXEase's ledger.")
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
              let isReadOnly = Self.integerFlag(record["smb_read_only"]) else {
            throw ServiceError.invalidConfiguration("macOS returned an incomplete SMB sharing record.")
        }
        let directory = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
        return ListedShare(directory: directory, smbName: smbName, isSMBShared: isShared, isReadOnly: isReadOnly)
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
        let data = try encoder.encode(activeShares())
        try data.write(to: ledgerURL, options: [.atomic, .completeFileProtectionUnlessOpen])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: ledgerURL.path)
    }
}

private struct ListedShare: Sendable, Equatable {
    let directory: URL
    let smbName: String
    let isSMBShared: Bool
    let isReadOnly: Bool
}
