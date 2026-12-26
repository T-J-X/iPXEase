import CryptoKit
import Darwin
import Foundation
import PXECore

/// A proposal for the app-owned, unprivileged servicing boundary. These DTOs
/// carry facts, never worker authentication or permission to publish an image.
public struct WindowsServicingScope: Codable, Hashable, Sendable {
    public var imageID: UUID
    public var profileID: UUID
    public var catalogRevision: UInt64
    public var generationID: UUID
    public var hardwareEvidenceSHA256: String
    public var sourceImageSHA256: String
    public var sourceImageByteCount: Int64
    public var sourceProfileRevision: UInt64
    public var hardwareEvidenceProvenance: String
    public var hardwareEvidenceReviewedAt: Int64
    public var hardwareEvidenceExpiresAt: Int64
    public var target: WindowsDriverTargetInventory
    public init(imageID: UUID, profileID: UUID, catalogRevision: UInt64, generationID: UUID,
                hardwareEvidenceSHA256: String, sourceImageSHA256: String, sourceImageByteCount: Int64, sourceProfileRevision: UInt64,
                hardwareEvidenceProvenance: String = "Operator-reviewed imported inventory",
                hardwareEvidenceReviewedAt: Int64? = nil, hardwareEvidenceExpiresAt: Int64? = nil,
                target: WindowsDriverTargetInventory) {
        self.imageID = imageID; self.profileID = profileID; self.catalogRevision = catalogRevision; self.generationID = generationID
        self.hardwareEvidenceSHA256 = hardwareEvidenceSHA256; self.hardwareEvidenceProvenance = hardwareEvidenceProvenance
        self.sourceImageSHA256 = sourceImageSHA256; self.sourceImageByteCount = sourceImageByteCount; self.sourceProfileRevision = sourceProfileRevision
        let reviewedAt = hardwareEvidenceReviewedAt ?? Int64(Date().timeIntervalSince1970)
        self.hardwareEvidenceReviewedAt = reviewedAt
        let (defaultExpiry, overflow) = reviewedAt.addingReportingOverflow(3_600)
        self.hardwareEvidenceExpiresAt = hardwareEvidenceExpiresAt ?? (overflow ? 0 : defaultExpiry)
        self.target = target
    }
}

public struct WindowsServicingFile: Codable, Hashable, Sendable {
    public var relativePath: String
    public var byteCount: Int64
    public var sha256: String
}

public struct WindowsServicingWIMTarget: Codable, Hashable, Sendable {
    public var index: Int
    public var architecture: MachineArchitecture
    public var build: UInt32
    public var servicingBuild: UInt32
    public var edition: String
    public var imageName: String
    public var installationType: String
}

public struct WindowsServicingPackage: Codable, Hashable, Sendable {
    public var id: UUID
    public var sourceID: UUID
    public var inf: WindowsServicingFile
    public var catalog: WindowsServicingFile
    public var payload: [WindowsServicingFile]
    public var hardwareIDs: [String]
    public var operatingSystems: [String]
    public var provider: String
    public var provenance: String
    public var license: String
    public var closureSHA256: String
}

public struct WindowsServicingManifest: Codable, Hashable, Sendable {
    public var schemaVersion: Int = 1
    public var jobID: UUID
    public var scope: WindowsServicingScope
    public var input: WindowsServicingFile
    public var target: WindowsServicingWIMTarget
    public var packages: [WindowsServicingPackage]
}

public enum WindowsServicingError: Error, LocalizedError, Equatable, Sendable {
    case invalidSelection
    case unsafeSource
    case sourceChanged
    case workerUnavailable
    case unsupportedWorker
    case invalidWorkerEvidence
    case invalidOutput
    case busy
    case deadlineExceeded

    public var errorDescription: String? {
        switch self {
        case .invalidSelection: "The WIM, exact driver closure or target hardware selection is incomplete or inconsistent. Review the selection."
        case .unsafeSource: "Open the selected WIM and driver folder with read-only access; linked or special files are unsupported."
        case .sourceChanged: "A selected servicing input changed. Verify the original source and prepare a new request."
        case .workerUnavailable: "Configure an enrolled x64 Windows servicing worker and its reviewed ADK, WinPE, DISM and signature-verification policy."
        case .unsupportedWorker: "The worker does not match this target's reviewed architecture, tool or security-patch policy."
        case .invalidWorkerEvidence: "Worker completion could not be authenticated. The job stays reserved until cleanup is confirmed."
        case .invalidOutput: "The derived WIM or worker receipt does not match the selected job. The original inputs are preserved."
        case .busy: "Another servicing job still owns its worker or cleanup. Wait for completion or reconcile the retained job."
        case .deadlineExceeded: "The servicing deadline expired. Worker cleanup must finish before another request can begin."
        }
    }
}

/// Private construction binds each manifest identity to an owned duplicate of
/// an actual read-only descriptor. A decoded manifest cannot create this object.
/// A trusted adapter may borrow these handles only until its physical call ends.
public final class PreparedWindowsServicingJob: @unchecked Sendable {
    public let manifest: WindowsServicingManifest
    public let manifestSHA256: String
    public let inputWIM: FileHandle
    public let driverFiles: [String: FileHandle]
    private let seals: [String: ReadOnlyISODescriptorVerifier.Seal]

    fileprivate init(
        manifest: WindowsServicingManifest, inputWIM: FileHandle,
        driverFiles: [String: FileHandle], seals: [String: ReadOnlyISODescriptorVerifier.Seal]
    ) throws {
        self.manifest = manifest
        self.manifestSHA256 = try WindowsServicingEncoding.digest(manifest)
        self.inputWIM = inputWIM
        self.driverFiles = driverFiles
        self.seals = seals
    }

    deinit {
        try? inputWIM.close()
        for handle in driverFiles.values { try? handle.close() }
    }

    /// Verification reads descriptors from offset zero without changing shared
    /// seek positions. Call before transfer and after the worker physically ends.
    public func reverify(deadline: Date) async throws {
        try await verify(inputWIM, file: manifest.input, key: "input.wim", deadline: deadline)
        for file in Set(manifest.packages.flatMap { [$0.inf, $0.catalog] + $0.payload })
            .sorted(by: { $0.relativePath < $1.relativePath }) {
            guard let handle = driverFiles[file.relativePath] else { throw WindowsServicingError.sourceChanged }
            try await verify(handle, file: file, key: "driver/" + file.relativePath, deadline: deadline)
        }
    }

    private func verify(_ handle: FileHandle, file: WindowsServicingFile, key: String, deadline: Date) async throws {
        try WindowsServicingEncoding.check(deadline)
        guard try ReadOnlyISODescriptorVerifier.seal(descriptor: handle.fileDescriptor,
            failureMessage: "The servicing source changed.") == seals[key] else {
            throw WindowsServicingError.sourceChanged
        }
        let verified = try await ReadOnlyISODescriptorVerifier.verify(
            descriptor: handle.fileDescriptor, expectedByteCount: file.byteCount,
            expectedSHA256: file.sha256, label: "read-only servicing input"
        )
        try WindowsServicingEncoding.check(deadline)
        guard verified.seal == seals[key] else { throw WindowsServicingError.sourceChanged }
    }
}

public enum WindowsServicingPreparation {
    public static let maximumWIMBytes: Int64 = 16 * 1_024 * 1_024 * 1_024
    public static let maximumDriverBytes: Int64 = 4 * 1_024 * 1_024 * 1_024

    /// The caller resolves bookmarks and retains its access lease until the
    /// physical worker ends. No absolute source path crosses this boundary.
    /// Native preparation establishes closure identity, not signed-driver trust.
    public static func prepare(
        inputWIM: FileHandle, expectedInputSHA256: String, expectedInputBytes: Int64,
        imageIndex: Int, driverDirectory: FileHandle,
        selected: [WindowsDriverPackageRecord], scope: WindowsServicingScope,
        jobID: UUID = UUID(), deadline: Date
    ) async throws -> PreparedWindowsServicingJob {
        try WindowsServicingEncoding.check(deadline)
        guard scope.imageID != PXECoreContractIdentifiers.zeroUUID,
              scope.profileID != PXECoreContractIdentifiers.zeroUUID,
              scope.generationID != PXECoreContractIdentifiers.zeroUUID,
              jobID != PXECoreContractIdentifiers.zeroUUID,
              (1...UInt64(Int64.max)).contains(scope.catalogRevision),
              WindowsServicingEncoding.isDigest(scope.hardwareEvidenceSHA256),
              WindowsServicingEncoding.isDigest(scope.sourceImageSHA256),
              scope.sourceImageByteCount > 0, scope.sourceImageByteCount <= 64 * 1_024 * 1_024 * 1_024,
              scope.sourceProfileRevision > 0, scope.sourceProfileRevision <= UInt64(Int64.max),
              WindowsServicingEncoding.boundedText(scope.hardwareEvidenceProvenance),
              scope.hardwareEvidenceReviewedAt >= 0,
              scope.hardwareEvidenceReviewedAt <= Int64(Date().timeIntervalSince1970),
              scope.hardwareEvidenceExpiresAt > Int64(Date().timeIntervalSince1970),
              scope.hardwareEvidenceExpiresAt <= scope.hardwareEvidenceReviewedAt + 3_600,
              scope.target.architecture == .x86_64,
              WindowsServicingEncoding.boundedText(scope.target.operatingSystem),
              !scope.target.hardwareIDs.isEmpty, scope.target.hardwareIDs.count <= 256,
              WindowsServicingEncoding.isDigest(expectedInputSHA256),
              (1...maximumWIMBytes).contains(expectedInputBytes),
              !selected.isEmpty, selected.count <= 64,
              Set(selected.map(\.id)).count == selected.count else { throw WindowsServicingError.invalidSelection }
        let requestedIDs = try normalizedHardwareIDs(scope.target.hardwareIDs)
        let input = try duplicateReadOnly(inputWIM, directory: false)
        let directory = try duplicateReadOnly(driverDirectory, directory: true)
        defer { try? directory.close() }
        var files: [String: FileHandle] = [:]
        var transferred = false
        defer {
            if !transferred {
                try? input.close()
                for handle in files.values { try? handle.close() }
            }
        }
        let inputVerification = try await ReadOnlyISODescriptorVerifier.verify(
            descriptor: input.fileDescriptor, expectedByteCount: expectedInputBytes,
            expectedSHA256: expectedInputSHA256, label: "original servicing WIM"
        )
        try WindowsServicingEncoding.check(deadline)
        let wim = try WindowsWIMInspector.inspect(fileHandle: input)
        guard let image = wim.entries.first(where: { $0.index == imageIndex }),
              image.architecture == scope.target.architecture,
              image.versionMajor == 10, image.versionMinor == 0,
              let build = image.build, build >= 10_240,
              let servicingBuild = image.servicingBuild,
              let edition = image.editionID, WindowsServicingEncoding.boundedText(edition),
              let imageName = image.name, WindowsServicingEncoding.boundedText(imageName),
              let installationType = image.installationType,
              ["Client", "WindowsPE"].contains(installationType) else { throw WindowsServicingError.invalidSelection }
        var declarations: [String: String] = [:]
        var foldedPaths: [String: String] = [:]
        var packages: [WindowsServicingPackage] = []
        var covered: Set<String> = []
        var totalBytes: Int64 = 0
        var seals: [String: ReadOnlyISODescriptorVerifier.Seal] = ["input.wim": inputVerification.seal]

        func declare(_ path: String, digest: String) throws {
            _ = try ManagedRelativePath(path)
            guard path.utf8.count <= 512, WindowsServicingEncoding.isDigest(digest),
                  !path.contains(":"), !path.contains("\\"),
                  !path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
                  path.split(separator: "/").allSatisfy({ part in
                      let base = part.split(separator: ".").first?.uppercased() ?? ""
                      let reserved = ["CON", "PRN", "AUX", "NUL"] + (1...9).flatMap { ["COM\($0)", "LPT\($0)"] }
                      return !part.hasPrefix(".") && !part.hasSuffix(".") && !part.hasSuffix(" ")
                          && !part.contains(where: { "<>\"|?*".contains($0) }) && !reserved.contains(base)
                  }) else {
                throw WindowsServicingError.invalidSelection
            }
            let folded = path.lowercased()
            guard foldedPaths[folded] == nil || foldedPaths[folded] == path,
                  declarations[path] == nil || declarations[path] == digest else {
                throw WindowsServicingError.invalidSelection
            }
            foldedPaths[folded] = path
            declarations[path] = digest
            guard declarations.count <= 1_024 else { throw WindowsServicingError.invalidSelection }
        }

        for package in selected.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            try WindowsServicingEncoding.check(deadline)
            guard package.id != PXECoreContractIdentifiers.zeroUUID,
                  package.sourceID != PXECoreContractIdentifiers.zeroUUID,
                  package.architecture == image.architecture,
                  package.installPhases.contains(.offlineServicing),
                  package.decoratedOSConstraints.contains(scope.target.operatingSystem),
                  package.decoratedOSConstraints.count <= 32,
                  package.decoratedOSConstraints.allSatisfy(WindowsServicingEncoding.boundedText),
                  WindowsServicingEncoding.boundedText(package.provider),
                  WindowsServicingEncoding.boundedText(package.provenance),
                  WindowsServicingEncoding.boundedText(package.license),
                  let catalogPath = package.catalogRelativePath, let catalogDigest = package.catalogSHA256,
                  package.infRelativePath.lowercased().hasSuffix(".inf"),
                  catalogPath.lowercased().hasSuffix(".cat"),
                  !package.payloadRelativePaths.isEmpty, package.payloadRelativePaths.count <= 256,
                  Set(package.payloadRelativePaths).count == package.payloadRelativePaths.count,
                  Set(package.payloadRelativePaths) == Set(package.payloadSHA256.keys),
                  ![.unsigned, .tampered, .revoked, .expired, .unsupported].contains(package.trust) else {
                throw WindowsServicingError.invalidSelection
            }
            let packageIDs = try normalizedHardwareIDs(package.hardwareIDs)
            let matches = Set(packageIDs).intersection(requestedIDs)
            guard !matches.isEmpty else { throw WindowsServicingError.invalidSelection }
            covered.formUnion(matches)
            let closure = [package.infRelativePath, catalogPath] + package.payloadRelativePaths
            guard Set(closure).count == closure.count else { throw WindowsServicingError.invalidSelection }
            try declare(package.infRelativePath, digest: package.infSHA256)
            try declare(catalogPath, digest: catalogDigest)
            for (path, digest) in package.payloadSHA256 { try declare(path, digest: digest) }
        }
        guard covered == Set(requestedIDs) else { throw WindowsServicingError.invalidSelection }
        for (path, digest) in declarations.sorted(by: { $0.key < $1.key }) {
            try WindowsServicingEncoding.check(deadline)
            let handle = try openFile(path, directory: directory.fileDescriptor)
            files[path] = handle
            let initial = try ReadOnlyISODescriptorVerifier.seal(descriptor: handle.fileDescriptor,
                failureMessage: "A selected driver file is not regular.")
            guard initial.byteCount > 0, initial.byteCount <= maximumDriverBytes - totalBytes else {
                throw WindowsServicingError.invalidSelection
            }
            let verification = try await ReadOnlyISODescriptorVerifier.verify(
                descriptor: handle.fileDescriptor, expectedByteCount: initial.byteCount,
                expectedSHA256: digest, label: "selected driver closure"
            )
            let (newTotal, overflow) = totalBytes.addingReportingOverflow(verification.byteCount)
            guard !overflow, verification.byteCount > 0, newTotal <= maximumDriverBytes else {
                throw WindowsServicingError.invalidSelection
            }
            totalBytes = newTotal
            guard verification.seal == initial else { throw WindowsServicingError.sourceChanged }
            seals["driver/" + path] = verification.seal
        }
        func artifact(_ path: String) throws -> WindowsServicingFile {
            guard let seal = seals["driver/" + path], let digest = declarations[path] else { throw WindowsServicingError.invalidSelection }
            return .init(relativePath: path, byteCount: seal.byteCount, sha256: digest)
        }
        for package in selected.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            guard let catalogPath = package.catalogRelativePath else { throw WindowsServicingError.invalidSelection }
            let inf = try artifact(package.infRelativePath)
            let catalog = try artifact(catalogPath)
            let payload = try package.payloadRelativePaths.sorted().map(artifact)
            packages.append(.init(id: package.id, sourceID: package.sourceID, inf: inf, catalog: catalog,
                payload: payload, hardwareIDs: try normalizedHardwareIDs(package.hardwareIDs),
                operatingSystems: package.decoratedOSConstraints.sorted(), provider: package.provider,
                provenance: package.provenance, license: package.license,
                closureSHA256: try WindowsServicingEncoding.digest(([inf, catalog] + payload).sorted { $0.relativePath < $1.relativePath })))
        }
        let manifest = WindowsServicingManifest(jobID: jobID, scope: scope,
            input: .init(relativePath: "input.wim", byteCount: expectedInputBytes, sha256: expectedInputSHA256),
            target: .init(index: image.index, architecture: image.architecture, build: build,
                servicingBuild: servicingBuild, edition: edition, imageName: imageName, installationType: installationType), packages: packages)
        let prepared = try PreparedWindowsServicingJob(manifest: manifest, inputWIM: input, driverFiles: files, seals: seals)
        transferred = true
        try await prepared.reverify(deadline: deadline)
        return prepared
    }

    private static func normalizedHardwareIDs(_ values: [String]) throws -> [String] {
        guard !values.isEmpty, values.count <= 256,
              values.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 160 && $0.unicodeScalars.allSatisfy {
                  $0.isASCII && !$0.properties.isWhitespace && !CharacterSet.controlCharacters.contains($0)
              } }) else { throw WindowsServicingError.invalidSelection }
        let normalized = values.map { $0.uppercased() }
        guard Set(normalized).count == normalized.count else { throw WindowsServicingError.invalidSelection }
        return normalized.sorted()
    }

    private static func duplicateReadOnly(_ handle: FileHandle, directory: Bool) throws -> FileHandle {
        let flags = fcntl(handle.fileDescriptor, F_GETFL)
        var metadata = stat()
        guard flags >= 0, flags & O_ACCMODE == O_RDONLY,
              fstat(handle.fileDescriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == (directory ? S_IFDIR : S_IFREG) else { throw WindowsServicingError.unsafeSource }
        let duplicate = fcntl(handle.fileDescriptor, F_DUPFD_CLOEXEC, 0)
        guard duplicate >= 0 else { throw WindowsServicingError.unsafeSource }
        return FileHandle(fileDescriptor: duplicate, closeOnDealloc: true)
    }

    private static func openFile(_ path: String, directory: Int32) throws -> FileHandle {
        let components = path.split(separator: "/").map(String.init)
        guard let filename = components.last else { throw WindowsServicingError.unsafeSource }
        var owned: [Int32] = []
        defer { owned.forEach { _ = close($0) } }
        var parent = directory
        for component in components.dropLast() {
            let child = openat(parent, component, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard child >= 0 else { throw WindowsServicingError.unsafeSource }
            owned.append(child); parent = child
        }
        let descriptor = openat(parent, filename, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw WindowsServicingError.unsafeSource }
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }
}

enum WindowsServicingEncoding {
    static func data<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }
    static func digest<T: Encodable>(_ value: T) throws -> String { sha256(try data(value)) }
    static func sha256(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    static func isDigest(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
    static func boundedText(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 512 && value.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
    }
    static func check(_ deadline: Date) throws {
        try Task.checkCancellation()
        guard deadline > Date() else { throw WindowsServicingError.deadlineExceeded }
    }
}
