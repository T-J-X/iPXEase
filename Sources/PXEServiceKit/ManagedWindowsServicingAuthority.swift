import Darwin
import Foundation
import PXECore

/// Authority captured from the actual current control-plane library, not a
/// decoded client manifest. Imported hardware JSON is evidence of the user's
/// selection; it is never labelled a live authenticated hardware discovery.
final class ManagedWindowsServicingAuthority: @unchecked Sendable {
    private let library: ManagedLibrary
    private let request: WindowsServicingPreparationRequest
    private let image: ManagedBootImage
    private let profile: BootProfile
    private let hardware: WindowsDriverTargetInventory
    private let hardwareHandle: FileHandle
    private let hardwareSeal: ReadOnlyISODescriptorVerifier.Seal
    private let input: FileHandle
    private let inputIdentity: ExtractedAssetIntegrityRecord
    private let drivers: FileHandle
    private let package: WindowsDriverPackageRecord
    private let source: FileHandle
    private let sourceURL: URL
    private let sourceSeal: ReadOnlyISODescriptorVerifier.Seal
    private let generationID: UUID
    private let reviewedAt: Int64
    var profileRevision: UInt64 { profile.revision }
    var imageSHA256: String { image.sha256 ?? "" }
    private init(library: ManagedLibrary, request: WindowsServicingPreparationRequest, image: ManagedBootImage,
                 profile: BootProfile, hardware: WindowsDriverTargetInventory, hardwareHandle: FileHandle,
                 hardwareSeal: ReadOnlyISODescriptorVerifier.Seal, input: FileHandle,
                 inputIdentity: ExtractedAssetIntegrityRecord, drivers: FileHandle, package: WindowsDriverPackageRecord,
                 source: FileHandle, sourceURL: URL, sourceSeal: ReadOnlyISODescriptorVerifier.Seal) {
        self.library = library; self.request = request; self.image = image; self.profile = profile
        self.hardware = hardware; self.hardwareHandle = hardwareHandle; self.hardwareSeal = hardwareSeal
        self.input = input; self.inputIdentity = inputIdentity; self.drivers = drivers; self.package = package
        self.source = source; self.sourceURL = sourceURL; self.sourceSeal = sourceSeal
        generationID = UUID()
        reviewedAt = Int64(Date().timeIntervalSince1970)
    }
    deinit { try? hardwareHandle.close(); try? input.close(); try? drivers.close(); try? source.close() }

    static func capture(library: ManagedLibrary, request: WindowsServicingPreparationRequest) async throws -> ManagedWindowsServicingAuthority {
        let catalog = try await library.catalogSnapshot()
        let metadata = try await library.catalogMetadataSnapshot()
        guard catalog.revision == request.expectedCatalogRevision,
              let image = catalog.images.first(where: { $0.id == request.imageID }), image.state == .ready,
              [.windows10, .windows11].contains(image.classification.family), image.storedFilename != nil,
              image.sourceIntegrityState == .verified, image.extractedAssetIntegrityState == .verified,
              let profile = metadata.profiles.first(where: { $0.id == request.profileID && $0.imageID == image.id }),
              let reference = profile.customization?.windowsDriverPayload,
              let record = image.extractedAssetIntegrity?.first(where: { $0.relativePath == "sources/boot.wim" }),
              request.imageIndex > 0, WindowsServicingEncoding.isDigest(request.hardwareInventorySHA256) else {
            throw WindowsServicingError.invalidSelection
        }
        let root = library.root
        let assessment = try await assess(library: library, image: image, root: root)
        guard assessment.isReady else { throw WindowsServicingError.sourceChanged }
        let hardwareHandle = try openReadOnly(request.hardwareInventoryURL)
        var handles: [FileHandle] = [hardwareHandle]
        var accepted = false
        defer { if !accepted { handles.forEach { try? $0.close() } } }
        guard let filename = image.storedFilename, let sourceSHA256 = image.sha256 else { throw WindowsServicingError.invalidSelection }
        let sourceURL = root.appendingPathComponent("Images/\(filename)")
        let source = try openManagedFile(sourceURL, beneath: root); handles.append(source)
        let sourceVerification = try await ReadOnlyISODescriptorVerifier.verify(descriptor: source.fileDescriptor,
            expectedByteCount: image.byteCount, expectedSHA256: sourceSHA256, label: "exact original managed Windows ISO")
        let seal = try ReadOnlyISODescriptorVerifier.seal(descriptor: hardwareHandle.fileDescriptor, failureMessage: "Hardware inventory is not a regular file.")
        guard seal.byteCount > 0, seal.byteCount <= 64 * 1_024 else { throw WindowsServicingError.invalidSelection }
        let hardwareBytes = try hardwareHandle.readToEnd() ?? Data()
        guard WindowsServicingEncoding.sha256(hardwareBytes) == request.hardwareInventorySHA256,
              Int64(hardwareBytes.count) == seal.byteCount,
              try ReadOnlyISODescriptorVerifier.seal(descriptor: hardwareHandle.fileDescriptor, failureMessage: "Hardware inventory changed.") == seal else {
            throw WindowsServicingError.sourceChanged
        }
        let hardware = try JSONDecoder().decode(WindowsDriverTargetInventory.self, from: hardwareBytes)
        guard hardware.architecture == .x86_64 else { throw WindowsServicingError.invalidSelection }
        let payload = try WindowsDriverPayloadImporter.resolveAndValidate(reference, libraryRoot: root)
        let payloadURL = root.appendingPathComponent("DriverPayloads/\(reference.sourceID.uuidString)", isDirectory: true)
        let inspection = try WindowsDriverInventory.inspect(url: payloadURL)
        let closure = try resolvePackageClosure(in: payload, inspection: inspection)
        let inf = closure.inf
        let infFile = closure.infFile
        let catFile = closure.catalogFile
        let packagePayload = closure.payloadFiles
        let driverDirectory = try openManagedDirectory(payloadURL, beneath: root)
        handles.append(driverDirectory)
        let inputURL = root.appendingPathComponent("Assets/\(image.id.uuidString)/sources/boot.wim")
        let input = try openManagedFile(inputURL, beneath: root); handles.append(input)
        _ = try await ReadOnlyISODescriptorVerifier.verify(descriptor: input.fileDescriptor,
            expectedByteCount: record.byteCount, expectedSHA256: record.sha256, label: "recorded managed boot WIM")
        // OS here is the exact requested selection label, not independently
        // established INF support. The Windows worker must validate target-OS
        // catalogue policy and applicable installed DISM hardware metadata.
        let package = WindowsDriverPackageRecord(id: reference.sourceID, sourceID: reference.sourceID,
            infRelativePath: infFile.filename, catalogRelativePath: catFile.filename,
            payloadRelativePaths: packagePayload.map(\.filename), infSHA256: infFile.sha256,
            catalogSHA256: catFile.sha256, payloadSHA256: Dictionary(uniqueKeysWithValues: packagePayload.map { ($0.filename, $0.sha256) }),
            provider: inf.provider ?? "Provider declared in selected INF", className: inf.className ?? "Selected driver",
            architecture: .x86_64, decoratedOSConstraints: [hardware.operatingSystem], hardwareIDs: inf.hardwareIDs,
            trust: .notEvaluated, installPhases: [.offlineServicing],
            provenance: "Current profile's verified managed payload \(reference.sourceID.uuidString)",
            license: "Operator-selected package; no redistribution licence is granted by IPXease")
        let authority = ManagedWindowsServicingAuthority(library: library, request: request, image: image,
            profile: profile, hardware: hardware, hardwareHandle: hardwareHandle, hardwareSeal: seal,
            input: input, inputIdentity: record, drivers: driverDirectory, package: package,
            source: source, sourceURL: sourceURL, sourceSeal: sourceVerification.seal)
        try await authority.validate(authority.scope)
        accepted = true; return authority
    }
    struct PackageClosure: Sendable {
        let inf: WindowsDriverSourceInspection.INFRecord
        let infFile: WindowsDriverPayloadFile
        let catalogFile: WindowsDriverPayloadFile
        let payloadFiles: [WindowsDriverPayloadFile]
    }

    /// The manifest has already passed resolveAndValidate, including flat ASCII
    /// filename and case-collision checks. Windows INF references ignore filename
    /// case; resolve them without rewriting sealed filenames, paths or digests.
    static func resolvePackageClosure(
        in payload: WindowsDriverPayloadManifest,
        inspection: WindowsDriverSourceInspection
    ) throws -> PackageClosure {
        guard Set(payload.files.map { $0.filename.lowercased() }).count == payload.files.count,
              let inf = inspection.records.first(where: { $0.relativePath == payload.infFilename }),
              inf.architectures.contains(.x86_64), let catalogPath = inf.catalogRelativePath,
              let infFile = payload.files.first(where: { $0.filename == inf.relativePath }),
              let catalogFile = payload.files.first(where: {
                  $0.filename.lowercased() == catalogPath.lowercased()
              }) else {
            throw WindowsServicingError.invalidSelection
        }
        let payloadFiles = payload.files.filter {
            $0.filename != infFile.filename && $0.filename != catalogFile.filename
        }
        guard !payloadFiles.isEmpty,
              Set(inf.payloadRelativePaths.map { $0.lowercased() })
                .isSubset(of: Set(payloadFiles.map { $0.filename.lowercased() })) else {
            throw WindowsServicingError.invalidSelection
        }
        return PackageClosure(inf: inf, infFile: infFile, catalogFile: catalogFile, payloadFiles: payloadFiles)
    }

    private var scope: WindowsServicingScope {
        .init(imageID: image.id, profileID: profile.id, catalogRevision: request.expectedCatalogRevision,
            generationID: generationID, hardwareEvidenceSHA256: request.hardwareInventorySHA256,
            sourceImageSHA256: imageSHA256, sourceImageByteCount: image.byteCount, sourceProfileRevision: profile.revision,
            hardwareEvidenceProvenance: "Operator-reviewed inventory JSON; exact source digest retained",
            hardwareEvidenceReviewedAt: reviewedAt, hardwareEvidenceExpiresAt: reviewedAt + 3_600, target: hardware)
    }
    func prepare(deadline: Date) async throws -> PreparedWindowsServicingJob {
        try await validate(scope)
        return try await WindowsServicingPreparation.prepare(inputWIM: input, expectedInputSHA256: inputIdentity.sha256,
            expectedInputBytes: inputIdentity.byteCount, imageIndex: request.imageIndex, driverDirectory: drivers,
            selected: [package], scope: scope, deadline: deadline)
    }
    func validate(_ supplied: WindowsServicingScope) async throws {
        guard supplied == scope, scope.hardwareEvidenceExpiresAt > Int64(Date().timeIntervalSince1970) else {
            throw WindowsServicingError.invalidSelection
        }
        let catalog = try await library.catalogSnapshot()
        let metadata = try await library.catalogMetadataSnapshot()
        guard catalog.revision == request.expectedCatalogRevision,
              catalog.images.first(where: { $0.id == image.id }) == image,
              metadata.profiles.first(where: { $0.id == profile.id }) == profile,
              try ReadOnlyISODescriptorVerifier.seal(descriptor: hardwareHandle.fileDescriptor,
                failureMessage: "Imported hardware evidence changed.") == hardwareSeal else {
            throw WindowsServicingError.invalidSelection
        }
        _ = try await ReadOnlyISODescriptorVerifier.verify(descriptor: hardwareHandle.fileDescriptor,
            expectedByteCount: hardwareSeal.byteCount, expectedSHA256: request.hardwareInventorySHA256, label: "imported hardware inventory")
        let root = library.root
        let namedSource = try Self.openManagedFile(sourceURL, beneath: root); defer { try? namedSource.close() }
        guard try ReadOnlyISODescriptorVerifier.seal(descriptor: source.fileDescriptor, failureMessage: "Original ISO changed.") == sourceSeal,
              try ReadOnlyISODescriptorVerifier.seal(descriptor: namedSource.fileDescriptor, failureMessage: "Original ISO path changed.") == sourceSeal else {
            throw WindowsServicingError.sourceChanged
        }
        guard let reference = profile.customization?.windowsDriverPayload else { throw WindowsServicingError.invalidSelection }
        _ = try WindowsDriverPayloadImporter.resolveAndValidate(reference, libraryRoot: root)
    }
    func verifyOriginalAfterService() async throws {
        guard let sha = image.sha256 else { throw WindowsServicingError.invalidSelection }
        _ = try await ReadOnlyISODescriptorVerifier.verify(descriptor: source.fileDescriptor,
            expectedByteCount: image.byteCount, expectedSHA256: sha, label: "preserved original managed Windows ISO")
        try await validate(scope)
    }
    @concurrent
    private static func assess(library: ManagedLibrary, image: ManagedBootImage, root: URL) async throws -> BootReadinessAssessment {
        let pack = try await library.activeRecipePack()
        let endpoint = try HTTPServerEndpoint(address: IPv4Address("127.0.0.1"))
        return BootReadinessValidator(manifest: BootRecipeManifest(recipes: pack.manifest.recipes), packID: pack.manifest.packID,
            packVersion: pack.manifest.version.description, manifestSHA256: pack.manifestSHA256,
            requirePackBinding: true, interruptionCheck: { try Task.checkCancellation() })
            .assess(image: image, libraryRoot: root, endpoint: endpoint, requireRecordedIntegrity: true)
    }
    private static func openReadOnly(_ url: URL) throws -> FileHandle {
        let fd = open(url.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw WindowsServicingError.unsafeSource }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }
    private static func openManagedDirectory(_ url: URL, beneath root: URL) throws -> FileHandle {
        try openManaged(url, beneath: root, directory: true)
    }
    private static func openManagedFile(_ url: URL, beneath root: URL) throws -> FileHandle {
        try openManaged(url, beneath: root, directory: false)
    }
    private static func openManaged(_ url: URL, beneath root: URL, directory: Bool) throws -> FileHandle {
        guard root.resolvingSymlinksInPath() == root, url.path.hasPrefix(root.path + "/") else { throw WindowsServicingError.unsafeSource }
        var descriptor = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw WindowsServicingError.unsafeSource }
        defer { if descriptor >= 0 { close(descriptor) } }
        let parts = url.path.dropFirst(root.path.count + 1).split(separator: "/").map(String.init)
        for (index, name) in parts.enumerated() {
            _ = try ManagedRelativePath(name)
            let isDirectory = index < parts.count - 1 || directory
            let child = openat(descriptor, name, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC | (isDirectory ? O_DIRECTORY : 0))
            guard child >= 0 else { throw WindowsServicingError.unsafeSource }
            close(descriptor); descriptor = child
        }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0, metadata.st_uid == geteuid(),
              metadata.st_mode & S_IFMT == (directory ? S_IFDIR : S_IFREG), metadata.st_mode & 0o022 == 0 else {
            throw WindowsServicingError.unsafeSource
        }
        let final = descriptor; descriptor = -1
        return FileHandle(fileDescriptor: final, closeOnDealloc: true)
    }
}
