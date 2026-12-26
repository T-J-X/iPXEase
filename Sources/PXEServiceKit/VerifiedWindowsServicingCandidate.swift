import Darwin
import Foundation
import PXECore

/// Non-decodable capture authority. Public UI values never construct it;
/// held descriptors and fresh current-library/receipt checks are required.
public final class VerifiedWindowsServicingCandidate: @unchecked Sendable {
    public let review: WindowsServicingCandidateReview
    public let image: ManagedBootImage
    public let profile: BootProfile
    public var binding: WindowsServicingQualificationDerivativeBinding {
        get throws { try WindowsServicingQualificationDerivativeBinding(candidate: review) }
    }
    let derivedWIM: FileHandle
    let originalISO: FileHandle
    let derivedURL: URL
    let originalISOURL: URL
    private let library: ManagedLibrary
    private let libraryRoot: URL
    private let candidateRoot: URL
    private let derivedSeal: ReadOnlyISODescriptorVerifier.Seal
    private let sourceSeal: ReadOnlyISODescriptorVerifier.Seal
    private let validateReceipt: @Sendable () async throws -> Void
    private let lock = NSLock()
    private var closed = false

    private init(review: WindowsServicingCandidateReview, image: ManagedBootImage, profile: BootProfile,
                 derivedWIM: FileHandle, originalISO: FileHandle, derivedURL: URL, originalISOURL: URL,
                 library: ManagedLibrary, libraryRoot: URL, candidateRoot: URL,
                 derivedSeal: ReadOnlyISODescriptorVerifier.Seal, sourceSeal: ReadOnlyISODescriptorVerifier.Seal,
                 validateReceipt: @escaping @Sendable () async throws -> Void) {
        self.review = review; self.image = image; self.profile = profile; self.derivedWIM = derivedWIM
        self.originalISO = originalISO; self.derivedURL = derivedURL; self.originalISOURL = originalISOURL
        self.library = library; self.libraryRoot = libraryRoot; self.candidateRoot = candidateRoot
        self.derivedSeal = derivedSeal; self.sourceSeal = sourceSeal; self.validateReceipt = validateReceipt
    }
    deinit { close() }
    public func close() {
        lock.withLock {
            guard !closed else { return }; closed = true
            try? derivedWIM.close(); try? originalISO.close()
        }
    }
    static func capture(
        review: WindowsServicingCandidateReview, library: ManagedLibrary, candidateRoot: URL,
        validateReceipt: @escaping @Sendable () async throws -> Void
    ) async throws -> VerifiedWindowsServicingCandidate {
        try await validateReceipt()
        let scope = review.manifest.scope
        let catalog = try await library.catalogSnapshot()
        let metadata = try await library.catalogMetadataSnapshot()
        guard catalog.revision == scope.catalogRevision,
              let image = catalog.images.first(where: { $0.id == scope.imageID }), image.state == .ready,
              image.sha256 == scope.sourceImageSHA256, image.byteCount == scope.sourceImageByteCount,
              let filename = image.storedFilename,
              let profile = metadata.profiles.first(where: { $0.id == scope.profileID && $0.imageID == image.id }),
              profile.revision == scope.sourceProfileRevision,
              let boot = image.extractedAssetIntegrity?.first(where: { $0.relativePath == "sources/boot.wim" }),
              boot.sha256 == review.manifest.input.sha256, boot.byteCount == review.manifest.input.byteCount else {
            throw WindowsServicingError.invalidSelection
        }
        let root = library.root
        let originalBoot = try Self.openBelow(root.appendingPathComponent("Assets/\(image.id.uuidString)/sources/boot.wim"), root: root)
        defer { try? originalBoot.close() }
        _ = try await ReadOnlyISODescriptorVerifier.verify(descriptor: originalBoot.fileDescriptor,
            expectedByteCount: review.manifest.input.byteCount, expectedSHA256: review.manifest.input.sha256,
            label: "current original boot WIM before derivative qualification")
        let sourceURL = root.appendingPathComponent("Images/\(filename)")
        let derivedURL = candidateRoot.appendingPathComponent("Candidates/\(review.id.uuidString)/derived.wim")
        let source = try openBelow(sourceURL, root: root)
        var derived: FileHandle?
        var accepted = false
        defer { if !accepted { try? source.close(); try? derived?.close() } }
        let output = try openBelow(derivedURL, root: candidateRoot); derived = output
        let sourceVerification = try await ReadOnlyISODescriptorVerifier.verify(descriptor: source.fileDescriptor,
            expectedByteCount: scope.sourceImageByteCount, expectedSHA256: scope.sourceImageSHA256, label: "original ISO for derivative capture")
        let outputVerification = try await ReadOnlyISODescriptorVerifier.verify(descriptor: output.fileDescriptor,
            expectedByteCount: review.output.byteCount, expectedSHA256: review.output.sha256, label: "derived WIM for explicit qualification")
        guard sourceVerification.seal.device != outputVerification.seal.device ||
                sourceVerification.seal.inode != outputVerification.seal.inode else { throw WindowsServicingError.invalidOutput }
        let token = VerifiedWindowsServicingCandidate(review: review, image: image, profile: profile,
            derivedWIM: output, originalISO: source, derivedURL: derivedURL, originalISOURL: sourceURL,
            library: library, libraryRoot: root, candidateRoot: candidateRoot,
            derivedSeal: outputVerification.seal, sourceSeal: sourceVerification.seal, validateReceipt: validateReceipt)
        try await token.validate()
        accepted = true; return token
    }
    public func validate() async throws {
        let borrowed: (FileHandle, FileHandle) = try lock.withLock {
            guard !closed else { throw WindowsServicingError.invalidSelection }
            let source = fcntl(originalISO.fileDescriptor, F_DUPFD_CLOEXEC, 0)
            guard source >= 0 else { throw WindowsServicingError.sourceChanged }
            let derived = fcntl(derivedWIM.fileDescriptor, F_DUPFD_CLOEXEC, 0)
            guard derived >= 0 else { Darwin.close(source); throw WindowsServicingError.sourceChanged }
            return (FileHandle(fileDescriptor: source, closeOnDealloc: true), FileHandle(fileDescriptor: derived, closeOnDealloc: true))
        }
        defer { try? borrowed.0.close(); try? borrowed.1.close() }
        try await validateReceipt()
        let scope = review.manifest.scope; let now = Int64(Date().timeIntervalSince1970)
        guard scope.hardwareEvidenceExpiresAt > now,
              review.receipt.signers.allSatisfy({ $0.status == .verified && $0.validUntil > now &&
                  $0.revocationCheckedAt <= now + 60 && $0.revocationCheckedAt >= now - 3_600 }) else {
            throw WindowsServicingError.invalidWorkerEvidence
        }
        let catalog = try await library.catalogSnapshot()
        let metadata = try await library.catalogMetadataSnapshot()
        guard catalog.revision == scope.catalogRevision,
              catalog.images.first(where: { $0.id == image.id }) == image,
              metadata.profiles.first(where: { $0.id == profile.id }) == profile,
              profile.revision == scope.sourceProfileRevision,
              image.extractedAssetIntegrity?.contains(where: { $0.relativePath == "sources/boot.wim" &&
                  $0.sha256 == review.manifest.input.sha256 && $0.byteCount == review.manifest.input.byteCount }) == true else {
            throw WindowsServicingError.invalidSelection
        }
        let originalBoot = try Self.openBelow(libraryRoot.appendingPathComponent("Assets/\(image.id.uuidString)/sources/boot.wim"), root: libraryRoot)
        defer { try? originalBoot.close() }
        _ = try await ReadOnlyISODescriptorVerifier.verify(descriptor: originalBoot.fileDescriptor,
            expectedByteCount: review.manifest.input.byteCount, expectedSHA256: review.manifest.input.sha256,
            label: "current original boot WIM for derivative capture")
        let namedSource = try Self.openBelow(originalISOURL, root: libraryRoot)
        let namedDerived = try Self.openBelow(derivedURL, root: candidateRoot)
        defer { try? namedSource.close(); try? namedDerived.close() }
        guard try ReadOnlyISODescriptorVerifier.seal(descriptor: borrowed.0.fileDescriptor, failureMessage: "Original ISO changed.") == sourceSeal,
              try ReadOnlyISODescriptorVerifier.seal(descriptor: namedSource.fileDescriptor, failureMessage: "Original ISO path changed.") == sourceSeal,
              try ReadOnlyISODescriptorVerifier.seal(descriptor: borrowed.1.fileDescriptor, failureMessage: "Derived WIM changed.") == derivedSeal,
              try ReadOnlyISODescriptorVerifier.seal(descriptor: namedDerived.fileDescriptor, failureMessage: "Derived WIM path changed.") == derivedSeal else {
            throw WindowsServicingError.sourceChanged
        }
        _ = try await ReadOnlyISODescriptorVerifier.verify(descriptor: borrowed.0.fileDescriptor,
            expectedByteCount: scope.sourceImageByteCount, expectedSHA256: scope.sourceImageSHA256, label: "current original ISO")
        _ = try await ReadOnlyISODescriptorVerifier.verify(descriptor: borrowed.1.fileDescriptor,
            expectedByteCount: review.output.byteCount, expectedSHA256: review.output.sha256, label: "current derived WIM")
        try await validateReceipt()
        try Task.checkCancellation()
    }
    /// A synchronous seal fence for descriptor-backed publisher clones. The
    /// asynchronous validate() performs full digests and current authority.
    func validateDerivedFileIdentity() throws {
        try lock.withLock {
            guard !closed,
                  try ReadOnlyISODescriptorVerifier.seal(descriptor: derivedWIM.fileDescriptor,
                    failureMessage: "Derived WIM changed.") == derivedSeal else { throw WindowsServicingError.sourceChanged }
        }
        let named = try Self.openBelow(derivedURL, root: candidateRoot); defer { try? named.close() }
        guard try ReadOnlyISODescriptorVerifier.seal(descriptor: named.fileDescriptor,
            failureMessage: "Derived WIM path changed.") == derivedSeal else { throw WindowsServicingError.sourceChanged }
    }
    private static func openBelow(_ url: URL, root: URL) throws -> FileHandle {
        guard root.resolvingSymlinksInPath() == root, url.path.hasPrefix(root.path + "/") else { throw WindowsServicingError.unsafeSource }
        var descriptor = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw WindowsServicingError.unsafeSource }
        defer { if descriptor >= 0 { Darwin.close(descriptor) } }
        let parts = url.path.dropFirst(root.path.count + 1).split(separator: "/").map(String.init)
        for (index, name) in parts.enumerated() {
            _ = try ManagedRelativePath(name)
            let next = openat(descriptor, name, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC |
                (index < parts.count - 1 ? O_DIRECTORY : 0))
            guard next >= 0 else { throw WindowsServicingError.unsafeSource }
            Darwin.close(descriptor); descriptor = next
        }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == geteuid(), metadata.st_mode & 0o022 == 0 else { throw WindowsServicingError.unsafeSource }
        let file = descriptor; descriptor = -1
        return FileHandle(fileDescriptor: file, closeOnDealloc: true)
    }
}
