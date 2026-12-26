import Darwin
import Foundation
import Security

enum LocalTestClientProcessInspection {
    static func identity(_ pid: Int32) throws -> LocalTestClientProcessIdentity? {
        guard pid > 1 else { throw ServiceError.leaseRejected }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else {
            if errno == ESRCH || kill(pid, 0) != 0 && errno == ESRCH { return nil }
            throw ServiceError.invalidConfiguration("The Test Boot process could not be inspected.")
        }
        // Zombies have physically exited; their parent still owns the reap.
        if info.pbi_status == UInt32(SZOMB) { return nil }
        var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else {
            throw ServiceError.invalidConfiguration("The Test Boot executable identity could not be inspected.")
        }
        return LocalTestClientProcessIdentity(processIdentifier: pid,
            parentProcessIdentifier: Int32(info.pbi_ppid), effectiveUserIdentifier: UInt32(info.pbi_uid),
            startTimeSeconds: UInt64(info.pbi_start_tvsec), startTimeMicroseconds: UInt64(info.pbi_start_tvusec),
            executablePath: String(decoding: path.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
    }

    static func loadedCodeHash(_ pid: Int32) throws -> String {
        var code: SecCode?
        let attributes = [kSecGuestAttributePid: NSNumber(value: pid)] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess, let code,
              SecCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), nil) == errSecSuccess else {
            throw ServiceError.invalidConfiguration("The running Test Boot process failed dynamic code validation.")
        }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else {
            throw ServiceError.invalidConfiguration("The running Test Boot process has no bound static representation.")
        }
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let values = information as? [CFString: Any], let bytes = values[kSecCodeInfoUnique] as? Data,
              SecCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), nil) == errSecSuccess else {
            throw ServiceError.invalidConfiguration("The running Test Boot process has no loaded CodeDirectory identity.")
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func architecture(_ pid: Int32) throws -> String {
        var architecture = proc_archinfo()
        let size = Int32(MemoryLayout<proc_archinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDARCHINFO, 0, &architecture, size) == size else { throw ServiceError.leaseRejected }
        switch architecture.p_cputype {
        case CPU_TYPE_ARM64: return "arm64"
        case CPU_TYPE_X86_64: return "x86_64"
        default: throw ServiceError.invalidConfiguration("The Test Boot provider process architecture is unsupported.")
        }
    }

    static func verifyGuardian(_ process: LocalTestClientProcessIdentity,
                               gui: LocalTestClientProcessIdentity) throws -> String {
        guard gui.executablePath.hasSuffix("/Contents/MacOS/IPXease"),
              gui.effectiveUserIdentifier == process.effectiveUserIdentifier else { throw ServiceError.leaseRejected }
        let directory = URL(fileURLWithPath: gui.executablePath).deletingLastPathComponent()
        let expected = directory.appendingPathComponent("IPXeaseLocalTestSupervisor").path
        guard process.executablePath == expected else { throw ServiceError.leaseRejected }
        // The authenticated GUI supplies only the containing installed bundle.
        // Every directory and the one fixed sibling are protected root-owned
        // objects; no caller provider path is opened here.
        let directoryFD = try RunnerSecureFilesystem.openProcessOwnedDirectory(at: directory)
        defer { close(directoryFD) }
        var directoryInfo = stat()
        guard fstat(directoryFD, &directoryInfo) == 0, directoryInfo.st_uid == 0 else { throw ServiceError.leaseRejected }
        let descriptor = openat(directoryFD, "IPXeaseLocalTestSupervisor", O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw ServiceError.leaseRejected }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == 0,
              info.st_nlink == 1, info.st_mode & mode_t(0o022) == 0 else { throw ServiceError.leaseRejected }
        try RunnerSecureFilesystem.validateRestrictiveExtendedACL(descriptor, role: "Test Boot supervisor")
        let staticIdentity = try XPCStaticCodeInspector.identity(at: URL(fileURLWithPath: expected))
        let dynamicHash = try loadedCodeHash(process.processIdentifier)
        guard staticIdentity.identifier == "dev.pxestudio.local-test-supervisor", !staticIdentity.isLinkerSigned,
              dynamicHash == staticIdentity.cdHash,
              let current = try identity(process.processIdentifier), current == process else { throw ServiceError.leaseRejected }
        var after = stat()
        guard fstatat(directoryFD, "IPXeaseLocalTestSupervisor", &after, AT_SYMLINK_NOFOLLOW) == 0,
              info.st_dev == after.st_dev, info.st_ino == after.st_ino,
              info.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec,
              info.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec else { throw ServiceError.leaseRejected }
        return dynamicHash
    }

    static func verifyProvider(_ process: LocalTestClientProcessIdentity,
                               request: LocalTestClientBridgePrepareRequest) throws {
        // Pure comparisons with the actual running code. Never open the path.
        guard process.executablePath == request.expectedQEMUExecutablePath,
              try loadedCodeHash(process.processIdentifier) == request.expectedQEMUCodeDirectoryHashHex,
              try architecture(process.processIdentifier) == request.expectedQEMUArchitecture,
              let current = try identity(process.processIdentifier), current == process else { throw ServiceError.leaseRejected }
    }

    static func terminate(_ record: LocalTestClientBridgeRecoveryRecord) async throws {
        try await terminateOne(record.gatedChild, acceptedCodeByPath: [
            record.gatedChild.executablePath: record.supervisorCodeDirectoryHashHex,
            record.expectedQEMUExecutablePath: record.expectedQEMUCodeDirectoryHashHex])
        try await terminateOne(record.guardian, acceptedCodeByPath: [
            record.guardian.executablePath: record.supervisorCodeDirectoryHashHex])
    }

    private static func terminateOne(_ expected: LocalTestClientProcessIdentity,
                                     acceptedCodeByPath: [String: String]) async throws {
        for (signal, duration) in [(SIGTERM, Duration.seconds(3)), (SIGINT, Duration.seconds(1)), (SIGKILL, Duration.seconds(2))] {
            guard let current = try identity(expected.processIdentifier) else { return }
            guard current.hasSameBirth(as: expected) else { return } // PID reused: no authority to signal.
            guard let expectedHash = acceptedCodeByPath[current.executablePath],
                  try loadedCodeHash(current.processIdentifier) == expectedHash else {
                throw ServiceError.invalidConfiguration("Test Boot cleanup retained an unexpected executable transition.")
            }
            // Recheck immediately before the signal. Parent may now be init
            // after app/guardian death; PID/birth/UID/code remains authority.
            guard let last = try identity(expected.processIdentifier), last == current else { continue }
            guard kill(last.processIdentifier, signal) == 0 || errno == ESRCH else {
                throw ServiceError.invalidConfiguration("The owned Test Boot child could not be signalled.")
            }
            let clock = ContinuousClock(), deadline = ContinuousClock().now.advanced(by: duration)
            while clock.now < deadline {
                guard let observed = try identity(expected.processIdentifier), observed.hasSameBirth(as: expected) else { return }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
        if let current = try identity(expected.processIdentifier), current.hasSameBirth(as: expected) {
            throw ServiceError.invalidConfiguration("The owned Test Boot child did not physically exit after SIGKILL.")
        }
    }
}

/// Receipt operations are descriptor-relative under the already validated
/// runner state root. Root fsyncs both the record and containing directory.
final class LocalTestClientBridgeRecoveryStore: @unchecked Sendable {
    private let root: URL
    init(stateRoot: URL) { root = stateRoot.appendingPathComponent("LocalTestClients", isDirectory: true) }

    private func directory() throws -> Int32 {
        let parent = try RunnerSecureFilesystem.openProcessOwnedDirectory(at: root.deletingLastPathComponent())
        defer { close(parent) }
        guard mkdirat(parent, "LocalTestClients", 0o700) == 0 || errno == EEXIST else { throw ServiceError.leaseRejected }
        let descriptor = openat(parent, "LocalTestClients", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw ServiceError.leaseRejected }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_uid == 0, info.st_mode & S_IFMT == S_IFDIR,
              info.st_mode & mode_t(0o7777) == 0o700 else { close(descriptor); throw ServiceError.leaseRejected }
        do { try RunnerSecureFilesystem.validateRestrictiveExtendedACL(descriptor, role: "Test Boot recovery directory") }
        catch { close(descriptor); throw error }
        return descriptor
    }

    func persist(_ record: LocalTestClientBridgeRecoveryRecord) throws {
        try write(.registered(record), bridgeID: record.bridgeID)
    }
    func persistPrepared(_ record: LocalTestClientBridgePreparedRecoveryRecord) throws {
        try write(.prepared(record), bridgeID: record.bridgeID)
    }
    private func write(_ record: LocalTestClientBridgeRecoveryEnvelope, bridgeID: UUID) throws {
        let descriptor = try directory()
        defer { close(descriptor) }
        let filename = bridgeID.uuidString + ".json", temporary = "." + UUID().uuidString + ".tmp"
        let file = openat(descriptor, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard file >= 0 else { throw ServiceError.leaseRejected }
        defer { close(file); _ = unlinkat(descriptor, temporary, 0) }
        let data = try JSONEncoder().encode(record)
        guard data.count <= 65_536 else { throw ServiceError.leaseRejected }
        try data.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                let count = Darwin.write(file, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { throw ServiceError.leaseRejected }
                offset += count
            }
        }
        guard fsync(file) == 0, renameat(descriptor, temporary, descriptor, filename) == 0,
              fsync(descriptor) == 0 else { throw ServiceError.leaseRejected }
    }

    func remove(_ bridgeID: UUID) throws {
        let descriptor = try directory()
        defer { close(descriptor) }
        guard unlinkat(descriptor, bridgeID.uuidString + ".json", 0) == 0 || errno == ENOENT else { throw ServiceError.leaseRejected }
        guard fsync(descriptor) == 0 else { throw ServiceError.leaseRejected }
    }

    func recoverBeforeAdmission() async throws {
        let descriptor = try directory()
        defer { close(descriptor) }
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path)
        guard names.count <= 32 else { throw ServiceError.invalidConfiguration("Too many retained Test Boot recovery receipts.") }
        for name in names {
            guard name.hasSuffix(".json"), let id = UUID(uuidString: String(name.dropLast(5))), name == id.uuidString + ".json" else {
                // A crash before atomic rename can leave one private temp file;
                // it grants no process authority and cannot be followed.
                if name.hasPrefix("."), name.hasSuffix(".tmp"), UUID(uuidString: String(name.dropFirst().dropLast(4))) != nil {
                    let temporary = openat(descriptor, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
                    guard temporary >= 0 else { throw ServiceError.leaseRejected }
                    var before = stat(), after = stat()
                    let trusted = fstat(temporary, &before) == 0 && before.st_uid == 0 && before.st_nlink == 1
                        && before.st_mode & S_IFMT == S_IFREG && before.st_mode & mode_t(0o7777) == 0o600
                        && before.st_size >= 0 && before.st_size <= 65_536
                    close(temporary)
                    guard trusted, fstatat(descriptor, name, &after, AT_SYMLINK_NOFOLLOW) == 0,
                          before.st_dev == after.st_dev, before.st_ino == after.st_ino,
                          unlinkat(descriptor, name, 0) == 0, fsync(descriptor) == 0 else { throw ServiceError.leaseRejected }
                    continue
                }
                throw ServiceError.invalidConfiguration("Unexpected file in Test Boot recovery state.")
            }
            let file = openat(descriptor, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
            guard file >= 0 else { throw ServiceError.leaseRejected }
            let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
            var info = stat()
            guard fstat(file, &info) == 0, info.st_uid == 0, info.st_nlink == 1,
                  info.st_mode & S_IFMT == S_IFREG, info.st_mode & mode_t(0o7777) == 0o600,
                  info.st_size > 0, info.st_size <= 65_536 else { throw ServiceError.leaseRejected }
            let data = try handle.readToEnd() ?? Data()
            guard data.count == Int(info.st_size) else { throw ServiceError.leaseRejected }
            let envelope = try JSONDecoder().decode(LocalTestClientBridgeRecoveryEnvelope.self, from: data)
            if case .prepared(let prepared) = envelope {
                guard prepared.schemaVersion == 1, prepared.bridgeID == id, prepared.ownerUserID > 0,
                      prepared.originalGUI.effectiveUserIdentifier == prepared.ownerUserID,
                      prepared.endpointReceipt.directoryInode > 0, prepared.endpointReceipt.socketInode > 0 else {
                    throw ServiceError.invalidConfiguration("The prepared Test Boot recovery receipt is invalid.")
                }
                try prepared.originalGUI.validate()
                try Self.removeRecoveredEndpoint(bridgeID: prepared.bridgeID, ownerUserID: prepared.ownerUserID,
                                                  receipt: prepared.endpointReceipt)
                try remove(prepared.bridgeID)
                continue
            }
            guard case .registered(let record) = envelope else { throw ServiceError.leaseRejected }
            guard record.schemaVersion == 1, record.bridgeID == id, record.ownerUserID > 0,
                  record.originalGUI.effectiveUserIdentifier == record.ownerUserID,
                  record.guardian.effectiveUserIdentifier == record.ownerUserID,
                  record.gatedChild.effectiveUserIdentifier == record.ownerUserID,
                  record.guardian.parentProcessIdentifier == record.originalGUI.processIdentifier,
                  record.gatedChild.parentProcessIdentifier == record.guardian.processIdentifier,
                  record.guardian.executablePath == record.gatedChild.executablePath,
                  record.guardian.executablePath != record.expectedQEMUExecutablePath,
                  record.endpointReceipt.directoryInode > 0, record.endpointReceipt.socketInode > 0,
                  ["arm64", "x86_64"].contains(record.expectedQEMUArchitecture),
                  record.guardian.executablePath.hasSuffix("/Contents/MacOS/IPXeaseLocalTestSupervisor"),
                  LocalTestBridgeValidation.comparisonPath(record.expectedQEMUExecutablePath),
                  LocalTestBridgeValidation.hex(record.providerID, count: 64),
                  [40, 64].contains(record.expectedQEMUCodeDirectoryHashHex.count),
                  LocalTestBridgeValidation.hex(record.expectedQEMUCodeDirectoryHashHex, count: record.expectedQEMUCodeDirectoryHashHex.count),
                  [40, 64].contains(record.supervisorCodeDirectoryHashHex.count),
                  LocalTestBridgeValidation.hex(record.supervisorCodeDirectoryHashHex, count: record.supervisorCodeDirectoryHashHex.count) else {
                throw ServiceError.invalidConfiguration("The Test Boot recovery receipt is invalid.")
            }
            try record.originalGUI.validate(); try record.guardian.validate(); try record.gatedChild.validate()
            try await LocalTestClientProcessInspection.terminate(record)
            try Self.removeRecoveredEndpoint(bridgeID: record.bridgeID, ownerUserID: record.ownerUserID, receipt: record.endpointReceipt)
            try remove(record.bridgeID)
        }
    }

    private static func removeRecoveredEndpoint(bridgeID: UUID, ownerUserID: UInt32, receipt: LocalTestClientBridgeEndpointReceipt) throws {
        let parent = Darwin.open("/private/tmp", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard parent >= 0 else { throw ServiceError.leaseRejected }
        defer { close(parent) }
        var parentInfo = stat()
        guard fstat(parent, &parentInfo) == 0, parentInfo.st_uid == 0,
              parentInfo.st_mode & S_IFMT == S_IFDIR, parentInfo.st_mode & S_ISVTX != 0 else { throw ServiceError.leaseRejected }
        let name = "IPXease-LocalTestBridge-" + bridgeID.uuidString
        let directory = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if directory < 0, errno == ENOENT { return }
        guard directory >= 0 else { throw ServiceError.leaseRejected }
        defer { close(directory) }
        var info = stat()
        guard fstat(directory, &info) == 0, info.st_uid == 0,
              UInt64(info.st_dev) == receipt.directoryDevice,
              UInt64(info.st_ino) == receipt.directoryInode,
              info.st_mode & mode_t(0o7777) == 0o710 else { throw ServiceError.leaseRejected }
        try RunnerSecureFilesystem.validateRestrictiveExtendedACL(directory, role: "recovered Test Boot endpoint")
        var socket = stat()
        if fstatat(directory, "ethernet.sock", &socket, AT_SYMLINK_NOFOLLOW) == 0 {
            guard UInt64(socket.st_dev) == receipt.socketDevice,
                  UInt64(socket.st_ino) == receipt.socketInode,
                  socket.st_mode & S_IFMT == S_IFSOCK, socket.st_uid == ownerUserID else { throw ServiceError.leaseRejected }
            guard unlinkat(directory, "ethernet.sock", 0) == 0 else { throw ServiceError.leaseRejected }
        } else if errno != ENOENT { throw ServiceError.leaseRejected }
        guard unlinkat(parent, name, AT_REMOVEDIR) == 0 || errno == ENOENT else { throw ServiceError.leaseRejected }
    }
}

public enum LocalTestClientCrashRecovery {
    /// The daemon calls this with its fixed validated state root before opening
    /// authenticated XPC admission. No wire request accepts this argument.
    public static func recoverBeforeAdmission(stateRoot: URL) async throws {
        try await LocalTestClientBridgeRecoveryStore(stateRoot: stateRoot).recoverBeforeAdmission()
    }
}
