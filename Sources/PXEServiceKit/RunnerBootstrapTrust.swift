import CryptoKit
import Darwin
import Foundation
import Security

struct RunnerBundleResourceSealVerifier: Sendable {
    private let verifyBody: @Sendable (URL) throws -> Void

    init(verify: @escaping @Sendable (URL) throws -> Void) {
        self.verifyBody = verify
    }

    func verify(thirdPartyRoot: URL) throws {
        try verifyBody(thirdPartyRoot)
    }

    static let production = Self { thirdPartyRoot in
        let standardizedRoot = thirdPartyRoot.standardizedFileURL
        let applicationBundle = standardizedRoot
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let expectedRoot = applicationBundle
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Resources", isDirectory: true)
            .appendingPathComponent("ThirdParty", isDirectory: true)
            .standardizedFileURL
        guard applicationBundle.pathExtension == "app",
              expectedRoot == standardizedRoot else {
            throw ServiceError.invalidConfiguration(
                "The runner component directory is not inside the enclosing application resources."
            )
        }

        let requirementText = try XPCClientCodeSigningValidator
            .siblingApplicationRequirement()
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(
            requirementText as CFString,
            [],
            &requirement
        ) == errSecSuccess,
              let requirement else {
            throw ServiceError.invalidConfiguration(
                "The enclosing application signing requirement is invalid."
            )
        }
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(
            applicationBundle as CFURL,
            [],
            &staticCode
        ) == errSecSuccess,
              let staticCode else {
            throw ServiceError.invalidConfiguration(
                "The enclosing application code signature is unavailable."
            )
        }
        let flags = SecCSFlags(
            rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate
        )
        guard SecStaticCodeCheckValidity(
            staticCode,
            flags,
            requirement
        ) == errSecSuccess else {
            throw ServiceError.invalidConfiguration(
                "The enclosing application identity or sealed resources failed code-signing validation."
            )
        }
    }

    static func testOnly(
        verify: @escaping @Sendable (URL) throws -> Void
    ) -> Self {
        Self(verify: verify)
    }
}

struct RunnerBootstrapTrustContext: Sendable {
    let resourceSealVerifier: RunnerBundleResourceSealVerifier
    let stateRoot: URL
    let expectedOwner: uid_t
    let expectedGroup: gid_t
    let sourceOpenedHook: @Sendable () async throws -> Void

    static let production = Self(
        resourceSealVerifier: .production,
        stateRoot: RunnerPrivilegedFilesystem.stateRoot,
        expectedOwner: 0,
        expectedGroup: 0,
        sourceOpenedHook: {}
    )

    static func testOnly(
        resourceSealVerifier: RunnerBundleResourceSealVerifier,
        stateRoot: URL,
        expectedOwner: uid_t = geteuid(),
        expectedGroup: gid_t = getegid(),
        sourceOpenedHook: @escaping @Sendable () async throws -> Void = {}
    ) -> Self {
        Self(
            resourceSealVerifier: resourceSealVerifier,
            stateRoot: stateRoot.standardizedFileURL,
            expectedOwner: expectedOwner,
            expectedGroup: expectedGroup,
            sourceOpenedHook: sourceOpenedHook
        )
    }
}

struct RunnerDNSMasqManifestProjection: Sendable, Equatable {
    struct DNSMasq: Sendable, Equatable {
        let version: String
        let binaryPath: String
        let binarySHA256: String
    }

    let schemaVersion: Int
    let dnsmasq: DNSMasq

    static func decode(_ data: Data) throws -> Self {
        do {
            let decoded = try JSONDecoder().decode(Decoded.self, from: data)
            let digest = decoded.components.dnsmasq.binarySHA256
            guard decoded.schemaVersion == 2,
                  decoded.components.dnsmasq.version == "2.93",
                  decoded.components.dnsmasq.binaryPath
                    == BundledComponentLocator.runnerDNSMasqRelativePath,
                  digest.utf8.count == 64,
                  digest.utf8.allSatisfy({ byte in
                      (byte >= 48 && byte <= 57)
                          || (byte >= 97 && byte <= 102)
                  }) else {
                throw ServiceError.invalidConfiguration(
                    "The bundled dnsmasq manifest projection is unsupported."
                )
            }
            return Self(
                schemaVersion: decoded.schemaVersion,
                dnsmasq: DNSMasq(
                    version: decoded.components.dnsmasq.version,
                    binaryPath: decoded.components.dnsmasq.binaryPath,
                    binarySHA256: digest
                )
            )
        } catch let error as ServiceError {
            throw error
        } catch {
            throw ServiceError.invalidConfiguration(
                "The bundled dnsmasq manifest projection is malformed."
            )
        }
    }

    private struct Decoded: Decodable {
        let schemaVersion: Int
        let components: Components
    }

    private struct Components: Decodable {
        let dnsmasq: StrictDNSMasq
    }

    private struct StrictDNSMasq: Decodable {
        private static let allowedKeys: Set<String> = [
            "architectures",
            "binaryPath",
            "binarySHA256",
            "disabledFeatures",
            "features",
            "sourceSHA256",
            "sourceURL",
            "version",
        ]

        let version: String
        let binaryPath: String
        let binarySHA256: String

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: DynamicCodingKey.self)
            let unknownKeys = Set(container.allKeys.map(\.stringValue))
                .subtracting(Self.allowedKeys)
            guard unknownKeys.isEmpty else {
                throw DecodingError.dataCorrupted(
                    .init(
                        codingPath: decoder.codingPath,
                        debugDescription: "Unknown dnsmasq fields: \(unknownKeys.sorted().joined(separator: ", "))."
                    )
                )
            }
            version = try container.decode(
                String.self,
                forKey: DynamicCodingKey("version")
            )
            binaryPath = try container.decode(
                String.self,
                forKey: DynamicCodingKey("binaryPath")
            )
            binarySHA256 = try container.decode(
                String.self,
                forKey: DynamicCodingKey("binarySHA256")
            )

            _ = try container.decodeIfPresent(
                [String].self,
                forKey: DynamicCodingKey("architectures")
            )
            _ = try container.decodeIfPresent(
                [String].self,
                forKey: DynamicCodingKey("disabledFeatures")
            )
            _ = try container.decodeIfPresent(
                [String].self,
                forKey: DynamicCodingKey("features")
            )
            _ = try container.decodeIfPresent(
                String.self,
                forKey: DynamicCodingKey("sourceSHA256")
            )
            _ = try container.decodeIfPresent(
                String.self,
                forKey: DynamicCodingKey("sourceURL")
            )
        }
    }

    private struct DynamicCodingKey: CodingKey, Hashable {
        let stringValue: String
        let intValue: Int? = nil

        init(_ stringValue: String) {
            self.stringValue = stringValue
        }

        init?(stringValue: String) {
            self.init(stringValue)
        }

        init?(intValue: Int) {
            return nil
        }
    }
}

public enum RunnerBootstrapExecutableInstallation {
    private static let directoryName = "Executables"
    private static let executablePrefix = "dnsmasq-"

    public static func validatePrivilegedStateRoot(_ stateRoot: URL) throws {
        try RunnerBootstrapInstaller.validateStateRoot(
            stateRoot.standardizedFileURL,
            expectedOwner: 0,
            expectedGroup: 0
        )
    }

    public static func expectedExecutableForOrphanRecovery(
        ledgerURL: URL,
        legacyBundledExecutable: URL,
        stateRoot: URL
    ) throws -> URL {
        guard FileManager.default.fileExists(atPath: ledgerURL.path) else {
            return legacyBundledExecutable.standardizedFileURL
        }
        let data = try Data(contentsOf: ledgerURL)
        guard data.count <= 16 * 1_024 else {
            throw ServiceError.invalidConfiguration(
                "The dnsmasq process ownership ledger exceeds its bound."
            )
        }
        let record = try JSONDecoder().decode(OwnedProcessRecord.self, from: data)
        let recordedURL = URL(fileURLWithPath: record.executablePath)
            .standardizedFileURL
        let legacy = legacyBundledExecutable.standardizedFileURL
        if recordedURL == legacy { return legacy }

        let expectedDirectory = stateRoot.standardizedFileURL
            .appendingPathComponent(directoryName, isDirectory: true)
        let name = recordedURL.lastPathComponent
        let digest = String(name.dropFirst(executablePrefix.count))
        guard recordedURL.deletingLastPathComponent() == expectedDirectory,
              name.hasPrefix(executablePrefix),
              digest.utf8.count == 64,
              digest.utf8.allSatisfy({ byte in
                  (byte >= 48 && byte <= 57)
                      || (byte >= 97 && byte <= 102)
              }) else {
            throw ServiceError.invalidConfiguration(
                "The dnsmasq process ledger names an executable outside the fixed runner installation."
            )
        }
        return recordedURL
    }

    static func executableURL(stateRoot: URL, digest: String) -> URL {
        stateRoot.standardizedFileURL
            .appendingPathComponent(directoryName, isDirectory: true)
            .appendingPathComponent(executablePrefix + digest)
    }
}

public enum RunnerStartupOrchestrator {
    public static func start<RecoveryState: Sendable, Prepared: Sendable, Admission: Sendable>(
        recoverProtectedSMB: @escaping @Sendable () async throws -> Void,
        recoverProxyDHCP: @escaping @Sendable () async throws -> RecoveryState,
        validateBundle: @escaping @Sendable (RecoveryState) async throws -> Prepared,
        openAdmission: @escaping @Sendable (RecoveryState, Prepared) async throws -> Admission
    ) async throws -> Admission {
        var failures: [String] = []
        do {
            try await recoverProtectedSMB()
        } catch {
            failures.append(
                "protected SMB recovery: \(error.localizedDescription)"
            )
        }

        let recoveryState: RecoveryState?
        do {
            recoveryState = try await recoverProxyDHCP()
        } catch {
            failures.append(
                "proxy-DHCP recovery: \(error.localizedDescription)"
            )
            recoveryState = nil
        }

        guard failures.isEmpty, let recoveryState else {
            throw ServiceError.invalidConfiguration(
                "The privileged runner could not complete startup recovery: "
                    + failures.joined(separator: "; ")
            )
        }
        let prepared = try await validateBundle(recoveryState)
        return try await openAdmission(recoveryState, prepared)
    }
}

enum RunnerBootstrapInstaller {
    private static let maximumManifestBytes = 1 * 1_024 * 1_024
    private static let maximumExecutableBytes = 64 * 1_024 * 1_024

    static func installDNSMasq(
        thirdPartyRoot: URL,
        context: RunnerBootstrapTrustContext
    ) async throws -> URL {
        let standardizedRoot = thirdPartyRoot.standardizedFileURL
        let stateRoot = context.stateRoot.standardizedFileURL
        try context.resourceSealVerifier.verify(thirdPartyRoot: standardizedRoot)

        let rootDescriptor = Darwin.open(
            standardizedRoot.path,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard rootDescriptor >= 0 else {
            throw bootstrapPOSIXFailure("open the sealed component directory")
        }
        defer { Darwin.close(rootDescriptor) }
        try validateDirectory(
            descriptor: rootDescriptor,
            url: standardizedRoot,
            owner: context.expectedOwner,
            group: context.expectedGroup,
            exactPermissions: nil
        )

        let manifestURL = standardizedRoot.appendingPathComponent("manifest.json")
        let manifestDescriptor = Darwin.openat(
            rootDescriptor,
            "manifest.json",
            O_RDONLY | O_CLOEXEC | O_NOFOLLOW
        )
        guard manifestDescriptor >= 0 else {
            throw bootstrapPOSIXFailure("open the sealed component manifest")
        }
        defer { Darwin.close(manifestDescriptor) }
        let initialManifest = try validateSourceFile(
            descriptor: manifestDescriptor,
            url: manifestURL,
            owner: context.expectedOwner,
            group: context.expectedGroup,
            requiresExecutableMode: false,
            maximumBytes: maximumManifestBytes
        )

        let sourceName = BundledComponentLocator.runnerDNSMasqRelativePath
        let sourceURL = standardizedRoot.appendingPathComponent(sourceName)
        let sourceDescriptor = Darwin.openat(
            rootDescriptor,
            sourceName,
            O_RDONLY | O_CLOEXEC | O_NOFOLLOW
        )
        guard sourceDescriptor >= 0 else {
            throw bootstrapPOSIXFailure("open the sealed dnsmasq executable")
        }
        defer { Darwin.close(sourceDescriptor) }
        let initialSource = try validateSourceFile(
            descriptor: sourceDescriptor,
            url: sourceURL,
            owner: context.expectedOwner,
            group: context.expectedGroup,
            requiresExecutableMode: true,
            maximumBytes: maximumExecutableBytes
        )

        try await context.sourceOpenedHook()
        try context.resourceSealVerifier.verify(thirdPartyRoot: standardizedRoot)
        try requirePathBinding(
            directoryDescriptor: rootDescriptor,
            name: "manifest.json",
            descriptorIdentity: initialManifest,
            role: "component manifest"
        )
        try requirePathBinding(
            directoryDescriptor: rootDescriptor,
            name: sourceName,
            descriptorIdentity: initialSource,
            role: "dnsmasq executable"
        )

        let manifestData = try readAll(
            descriptor: manifestDescriptor,
            maximumBytes: maximumManifestBytes,
            role: "component manifest"
        )
        let projection = try RunnerDNSMasqManifestProjection.decode(manifestData)
        try requireUnchanged(
            descriptor: manifestDescriptor,
            initial: initialManifest,
            role: "component manifest"
        )

        guard stateRoot == context.stateRoot.standardizedFileURL else {
            throw ServiceError.invalidConfiguration(
                "The runner executable installation root is not the fixed trusted state root."
            )
        }
        let installed = try installRetainedExecutable(
            sourceDescriptor: sourceDescriptor,
            sourceIdentity: initialSource,
            expectedDigest: projection.dnsmasq.binarySHA256,
            stateRoot: stateRoot,
            owner: context.expectedOwner,
            group: context.expectedGroup
        )

        do {
            try context.resourceSealVerifier.verify(thirdPartyRoot: standardizedRoot)
            try requireUnchanged(
                descriptor: manifestDescriptor,
                initial: initialManifest,
                role: "component manifest"
            )
            try requireUnchanged(
                descriptor: sourceDescriptor,
                initial: initialSource,
                role: "dnsmasq executable"
            )
            try requirePathBinding(
                directoryDescriptor: rootDescriptor,
                name: "manifest.json",
                descriptorIdentity: initialManifest,
                role: "component manifest"
            )
            try requirePathBinding(
                directoryDescriptor: rootDescriptor,
                name: sourceName,
                descriptorIdentity: initialSource,
                role: "dnsmasq executable"
            )
        } catch {
            try? removeManagedExecutableIfPresent(
                installed,
                stateRoot: stateRoot,
                owner: context.expectedOwner,
                group: context.expectedGroup
            )
            throw error
        }
        return installed
    }

    static func validateStateRoot(
        _ stateRoot: URL,
        expectedOwner: uid_t,
        expectedGroup: gid_t
    ) throws {
        let descriptor = Darwin.open(
            stateRoot.path,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard descriptor >= 0 else {
            throw bootstrapPOSIXFailure("open the fixed runner state root")
        }
        defer { Darwin.close(descriptor) }
        try validateDirectory(
            descriptor: descriptor,
            url: stateRoot,
            owner: expectedOwner,
            group: expectedGroup,
            exactPermissions: mode_t(0o700)
        )
    }

    private static func installRetainedExecutable(
        sourceDescriptor: Int32,
        sourceIdentity: DescriptorIdentity,
        expectedDigest: String,
        stateRoot: URL,
        owner: uid_t,
        group: gid_t
    ) throws -> URL {
        let stateDescriptor = Darwin.open(
            stateRoot.path,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard stateDescriptor >= 0 else {
            throw bootstrapPOSIXFailure("open the fixed runner state root")
        }
        defer { Darwin.close(stateDescriptor) }
        try validateDirectory(
            descriptor: stateDescriptor,
            url: stateRoot,
            owner: owner,
            group: group,
            exactPermissions: mode_t(0o700)
        )

        let directoryName = "Executables"
        let directoryCreated: Bool
        if Darwin.mkdirat(stateDescriptor, directoryName, mode_t(0o700)) == 0 {
            directoryCreated = true
        } else if errno == EEXIST {
            directoryCreated = false
        } else {
            throw bootstrapPOSIXFailure("create the private runner executable directory")
        }
        let directoryDescriptor = Darwin.openat(
            stateDescriptor,
            directoryName,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard directoryDescriptor >= 0 else {
            throw bootstrapPOSIXFailure("open the private runner executable directory")
        }
        defer { Darwin.close(directoryDescriptor) }
        let directoryURL = stateRoot.appendingPathComponent(
            directoryName,
            isDirectory: true
        )
        do {
            if directoryCreated {
                guard fchown(directoryDescriptor, owner, group) == 0,
                      fchmod(directoryDescriptor, mode_t(0o700)) == 0 else {
                    throw bootstrapPOSIXFailure(
                        "seal the private runner executable directory"
                    )
                }
                try synchronizeDescriptor(directoryDescriptor, full: true)
                try synchronizeDescriptor(stateDescriptor, full: false)
            }
            try validateDirectory(
                descriptor: directoryDescriptor,
                url: directoryURL,
                owner: owner,
                group: group,
                exactPermissions: mode_t(0o700)
            )
        } catch {
            if directoryCreated {
                _ = Darwin.unlinkat(stateDescriptor, directoryName, AT_REMOVEDIR)
                try? synchronizeDescriptor(stateDescriptor, full: false)
            }
            throw error
        }

        let name = "dnsmasq-" + expectedDigest
        let installedURL = directoryURL.appendingPathComponent(name)
        let createdDescriptor = Darwin.openat(
            directoryDescriptor,
            name,
            O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW,
            mode_t(0o600)
        )
        if createdDescriptor < 0 {
            guard errno == EEXIST else {
                throw bootstrapPOSIXFailure("create the sealed runner executable")
            }
            let existing = Darwin.openat(
                directoryDescriptor,
                name,
                O_RDONLY | O_CLOEXEC | O_NOFOLLOW
            )
            guard existing >= 0 else {
                throw bootstrapPOSIXFailure("open the sealed runner executable")
            }
            defer { Darwin.close(existing) }
            _ = try validateInstalledFile(
                descriptor: existing,
                url: installedURL,
                owner: owner,
                group: group,
                expectedDigest: expectedDigest
            )
            return installedURL
        }

        var retainInstalledFile = false
        defer {
            Darwin.close(createdDescriptor)
            if !retainInstalledFile {
                _ = Darwin.unlinkat(directoryDescriptor, name, 0)
                try? synchronizeDescriptor(directoryDescriptor, full: false)
            }
        }
        guard fchown(createdDescriptor, owner, group) == 0 else {
            throw bootstrapPOSIXFailure("assign the sealed runner executable owner")
        }
        let copied = try copyAndHash(
            sourceDescriptor: sourceDescriptor,
            destinationDescriptor: createdDescriptor,
            maximumBytes: maximumExecutableBytes
        )
        guard copied.byteCount == sourceIdentity.size,
              copied.digest == expectedDigest else {
            throw ServiceError.invalidConfiguration(
                "The retained dnsmasq descriptor does not match the sealed manifest digest."
            )
        }
        try requireUnchanged(
            descriptor: sourceDescriptor,
            initial: sourceIdentity,
            role: "dnsmasq executable"
        )
        guard fchmod(createdDescriptor, mode_t(0o500)) == 0 else {
            throw bootstrapPOSIXFailure("seal the installed runner executable mode")
        }
        try synchronizeDescriptor(createdDescriptor, full: true)
        let installedDigest = try hash(
            descriptor: createdDescriptor,
            maximumBytes: maximumExecutableBytes,
            role: "installed runner executable"
        )
        guard installedDigest == expectedDigest else {
            throw ServiceError.invalidConfiguration(
                "The installed runner executable failed its post-write digest verification."
            )
        }
        _ = try validateInstalledFile(
            descriptor: createdDescriptor,
            url: installedURL,
            owner: owner,
            group: group,
            expectedDigest: expectedDigest
        )
        try synchronizeDescriptor(directoryDescriptor, full: false)
        retainInstalledFile = true
        return installedURL
    }

    private static func removeManagedExecutableIfPresent(
        _ executable: URL,
        stateRoot: URL,
        owner: uid_t,
        group: gid_t
    ) throws {
        let expectedDirectory = stateRoot.appendingPathComponent(
            "Executables",
            isDirectory: true
        )
        guard executable.deletingLastPathComponent() == expectedDirectory,
              executable.lastPathComponent.hasPrefix("dnsmasq-") else {
            return
        }
        let descriptor = Darwin.open(
            executable.path,
            O_RDONLY | O_CLOEXEC | O_NOFOLLOW
        )
        guard descriptor >= 0 else { return }
        defer { Darwin.close(descriptor) }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == owner,
              metadata.st_gid == group,
              metadata.st_nlink == 1,
              metadata.st_mode & mode_t(0o7777) == mode_t(0o500) else {
            return
        }
        try rejectExtendedAccessControlList(
            descriptor: descriptor,
            url: executable
        )
        try FileManager.default.removeItem(at: executable)
    }

    private static func validateSourceFile(
        descriptor: Int32,
        url: URL,
        owner: uid_t,
        group: gid_t,
        requiresExecutableMode: Bool,
        maximumBytes: Int
    ) throws -> DescriptorIdentity {
        let identity = try descriptorIdentity(
            descriptor,
            operation: "inspect a sealed component"
        )
        let permissions = identity.mode & mode_t(0o7777)
        guard identity.mode & S_IFMT == S_IFREG,
              identity.owner == owner,
              identity.group == group,
              identity.linkCount == 1,
              identity.size > 0,
              identity.size <= off_t(maximumBytes),
              permissions & mode_t(0o7022) == 0,
              !requiresExecutableMode || permissions & mode_t(0o111) != 0 else {
            throw ServiceError.invalidConfiguration(
                "A sealed component has unsafe type, ownership, permissions, link count, or size."
            )
        }
        try rejectExtendedAccessControlList(descriptor: descriptor, url: url)
        return identity
    }

    private static func validateInstalledFile(
        descriptor: Int32,
        url: URL,
        owner: uid_t,
        group: gid_t,
        expectedDigest: String
    ) throws -> DescriptorIdentity {
        let identity = try descriptorIdentity(
            descriptor,
            operation: "inspect the installed runner executable"
        )
        guard identity.mode & S_IFMT == S_IFREG,
              identity.owner == owner,
              identity.group == group,
              identity.linkCount == 1,
              identity.size > 0,
              identity.size <= off_t(maximumExecutableBytes),
              identity.mode & mode_t(0o7777) == mode_t(0o500) else {
            throw ServiceError.invalidConfiguration(
                "The installed runner executable has unsafe metadata."
            )
        }
        try rejectExtendedAccessControlList(descriptor: descriptor, url: url)
        guard try hash(
            descriptor: descriptor,
            maximumBytes: maximumExecutableBytes,
            role: "installed runner executable"
        ) == expectedDigest else {
            throw ServiceError.invalidConfiguration(
                "The installed runner executable does not match its digest-named identity."
            )
        }
        return identity
    }

    private static func validateDirectory(
        descriptor: Int32,
        url: URL,
        owner: uid_t,
        group: gid_t,
        exactPermissions: mode_t?
    ) throws {
        let identity = try descriptorIdentity(
            descriptor,
            operation: "inspect a trusted runner directory"
        )
        let permissions = identity.mode & mode_t(0o7777)
        let modeIsValid = exactPermissions.map { permissions == $0 }
            ?? (permissions & mode_t(0o7022) == 0)
        guard identity.mode & S_IFMT == S_IFDIR,
              identity.owner == owner,
              identity.group == group,
              identity.linkCount >= 1,
              modeIsValid else {
            throw ServiceError.invalidConfiguration(
                "A runner trust directory has unsafe type, ownership, permissions, or link count."
            )
        }
        try rejectExtendedAccessControlList(descriptor: descriptor, url: url)
    }

    private static func requireUnchanged(
        descriptor: Int32,
        initial: DescriptorIdentity,
        role: String
    ) throws {
        let current = try descriptorIdentity(
            descriptor,
            operation: "reinspect the retained \(role) descriptor"
        )
        guard current == initial else {
            throw ServiceError.invalidConfiguration(
                "The retained \(role) changed while it was being validated."
            )
        }
    }

    private static func requirePathBinding(
        directoryDescriptor: Int32,
        name: String,
        descriptorIdentity: DescriptorIdentity,
        role: String
    ) throws {
        var metadata = stat()
        guard fstatat(
            directoryDescriptor,
            name,
            &metadata,
            AT_SYMLINK_NOFOLLOW
        ) == 0 else {
            throw bootstrapPOSIXFailure("rebind the retained \(role) path")
        }
        guard metadata.st_dev == descriptorIdentity.device,
              metadata.st_ino == descriptorIdentity.inode,
              metadata.st_mode & S_IFMT == S_IFREG else {
            throw ServiceError.invalidConfiguration(
                "The retained \(role) no longer matches its sealed resource path."
            )
        }
    }

    private static func readAll(
        descriptor: Int32,
        maximumBytes: Int,
        role: String
    ) throws -> Data {
        var result = Data()
        var offset: off_t = 0
        var buffer = [UInt8](repeating: 0, count: 64 * 1_024)
        while true {
            let count = buffer.withUnsafeMutableBytes { bytes in
                pread(descriptor, bytes.baseAddress, bytes.count, offset)
            }
            if count < 0, errno == EINTR { continue }
            guard count >= 0 else {
                throw bootstrapPOSIXFailure("read the retained \(role)")
            }
            if count == 0 { return result }
            guard result.count <= maximumBytes - count else {
                throw ServiceError.invalidConfiguration(
                    "The retained \(role) exceeds its byte bound."
                )
            }
            result.append(contentsOf: buffer.prefix(count))
            offset += off_t(count)
        }
    }

    private static func copyAndHash(
        sourceDescriptor: Int32,
        destinationDescriptor: Int32,
        maximumBytes: Int
    ) throws -> (digest: String, byteCount: off_t) {
        var hasher = SHA256()
        var offset: off_t = 0
        var buffer = [UInt8](repeating: 0, count: 256 * 1_024)
        while true {
            let count = buffer.withUnsafeMutableBytes { bytes in
                pread(sourceDescriptor, bytes.baseAddress, bytes.count, offset)
            }
            if count < 0, errno == EINTR { continue }
            guard count >= 0 else {
                throw bootstrapPOSIXFailure("read the retained dnsmasq executable")
            }
            if count == 0 { break }
            guard offset <= off_t(maximumBytes - count) else {
                throw ServiceError.invalidConfiguration(
                    "The retained dnsmasq executable exceeds its byte bound."
                )
            }
            try buffer.withUnsafeBytes { bytes in
                try writeAll(
                    descriptor: destinationDescriptor,
                    bytes: UnsafeRawBufferPointer(
                        start: bytes.baseAddress,
                        count: count
                    )
                )
            }
            hasher.update(data: Data(buffer.prefix(count)))
            offset += off_t(count)
        }
        return (
            hasher.finalize().map { String(format: "%02x", $0) }.joined(),
            offset
        )
    }

    private static func hash(
        descriptor: Int32,
        maximumBytes: Int,
        role: String
    ) throws -> String {
        var hasher = SHA256()
        var offset: off_t = 0
        var buffer = [UInt8](repeating: 0, count: 256 * 1_024)
        while true {
            let count = buffer.withUnsafeMutableBytes { bytes in
                pread(descriptor, bytes.baseAddress, bytes.count, offset)
            }
            if count < 0, errno == EINTR { continue }
            guard count >= 0 else {
                throw bootstrapPOSIXFailure("hash the retained \(role)")
            }
            if count == 0 { break }
            guard offset <= off_t(maximumBytes - count) else {
                throw ServiceError.invalidConfiguration(
                    "The retained \(role) exceeds its byte bound."
                )
            }
            hasher.update(data: Data(buffer.prefix(count)))
            offset += off_t(count)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func writeAll(
        descriptor: Int32,
        bytes: UnsafeRawBufferPointer
    ) throws {
        var written = 0
        while written < bytes.count {
            let count = Darwin.write(
                descriptor,
                bytes.baseAddress?.advanced(by: written),
                bytes.count - written
            )
            if count < 0, errno == EINTR { continue }
            guard count > 0 else {
                throw bootstrapPOSIXFailure("write the sealed runner executable")
            }
            written += count
        }
    }

    private static func descriptorIdentity(
        _ descriptor: Int32,
        operation: String
    ) throws -> DescriptorIdentity {
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0 else {
            throw bootstrapPOSIXFailure(operation)
        }
        return DescriptorIdentity(metadata)
    }

    private static func bootstrapPOSIXFailure(
        _ operation: String,
        code: Int32 = errno
    ) -> ServiceError {
        ServiceError.invalidConfiguration(
            "Could not \(operation): \(String(cString: strerror(code)))."
        )
    }

    private struct DescriptorIdentity: Equatable {
        let device: dev_t
        let inode: ino_t
        let mode: mode_t
        let owner: uid_t
        let group: gid_t
        let linkCount: nlink_t
        let size: off_t
        let modifiedSeconds: Int64
        let modifiedNanoseconds: Int64
        let changedSeconds: Int64
        let changedNanoseconds: Int64

        init(_ metadata: stat) {
            device = metadata.st_dev
            inode = metadata.st_ino
            mode = metadata.st_mode
            owner = metadata.st_uid
            group = metadata.st_gid
            linkCount = metadata.st_nlink
            size = metadata.st_size
            modifiedSeconds = Int64(metadata.st_mtimespec.tv_sec)
            modifiedNanoseconds = Int64(metadata.st_mtimespec.tv_nsec)
            changedSeconds = Int64(metadata.st_ctimespec.tv_sec)
            changedNanoseconds = Int64(metadata.st_ctimespec.tv_nsec)
        }
    }
}
