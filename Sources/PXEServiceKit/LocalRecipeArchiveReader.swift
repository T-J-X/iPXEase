import Darwin
import Foundation
import PXECore

/// Service-created authority over exact managed files. A caller cannot turn a
/// cached verification result or a claimed public trust flag into this value.
public struct LocalRecipeArchiveAuthority: Sendable {
    let archive: RecipePackArchive
    let trustRevision: UInt64
    let context: RecipePackVerificationContext
    let revalidate: @Sendable () throws -> Void

    init(archive: RecipePackArchive, trustRevision: UInt64,
         context: RecipePackVerificationContext,
         revalidate: @escaping @Sendable () throws -> Void) {
        self.archive = archive
        self.trustRevision = trustRevision
        self.context = context
        self.revalidate = revalidate
    }
}

/// Bounded, read-only, no-follow traversal of the managed recipe namespace.
/// Files are sealed before/after reading and paths are reopened to detect a
/// replaced directory or file. This never opens source ISOs or private keys.
struct LocalRecipeArchiveReader: Sendable {
    let root: URL
    let expectedOwner: uid_t
    let alternateOwner: uid_t?

    private struct TrustFile: Decodable {
        let publisherID: String
        let trustPolicy: RecipePackTrustPolicy
        let signatureAlgorithm: RecipePackSignatureAlgorithm
        let keyID: String
        let manifestSHA256: String
    }

    func load(_ record: RecipePackRecord) throws -> RecipePackArchive {
        guard LocalRecipePackScope.isLocal(record.packID),
              record.signatureAlgorithm == .ed25519,
              record.publisherID == LocalRecipeSigningIdentity.publisherID else {
            throw LocalRecipeTrustError.invalidApproval
        }
        // A valid scoped manifest will impose the stricter editor slug bound.
        guard try ManagedRelativePath(record.packID).rawValue == record.packID,
              !record.packID.contains("/"), !record.version.description.contains("/") else {
            throw LocalRecipeTrustError.invalidApproval
        }
        let canonicalRoot = root.resolvingSymlinksInPath().standardizedFileURL
        let rootFD = try openAbsoluteDirectory(canonicalRoot)
        defer { close(rootFD) }
        let rootSeal = try directorySeal(rootFD, owned: true)
        let packFD = try openDirectory(record.packID, parent: rootFD)
        defer { close(packFD) }
        let versionFD = try openDirectory(record.version.description, parent: packFD)
        defer { close(versionFD) }
        let versionSeal = try directorySeal(versionFD, owned: true)
        let manifestBytes = try read("manifest.json", parent: versionFD,
                                     maximum: RecipePackVerifier.maximumManifestBytes)
        let manifest = try RecipePackCanonicalizer.decode(manifestBytes)
        try LocalRecipePackScope.validate(manifest)
        let digest = RecipePackVerifier.sha256(manifestBytes)
        guard manifest.packID == record.packID, manifest.version == record.version,
              manifest.publisherID == record.publisherID, manifest.trustPolicy == record.trustPolicy,
              digest == record.manifestSHA256,
              try RecipePackCanonicalizer.encode(manifest) == manifestBytes,
              manifest.recipes.count == record.recipeCount,
              manifest.supportAssets.count == record.supportAssetCount else {
            throw LocalRecipeTrustError.invalidApproval
        }
        let digestBytes = try read("manifest.sha256", parent: versionFD, maximum: 65)
        guard digestBytes == Data((digest + "\n").utf8) else { throw LocalRecipeTrustError.invalidApproval }
        let signature = try read("signature.bin", parent: versionFD, maximum: 64)
        guard signature.count == 64 else { throw LocalRecipeTrustError.invalidApproval }
        let trust = try JSONDecoder().decode(TrustFile.self,
            from: read("trust.json", parent: versionFD, maximum: 16 * 1_024))
        guard trust.publisherID == record.publisherID, trust.trustPolicy == record.trustPolicy,
              trust.signatureAlgorithm == record.signatureAlgorithm, trust.keyID == record.keyID,
              trust.manifestSHA256 == digest else { throw LocalRecipeTrustError.invalidApproval }
        let assetsFD = try openDirectory("Assets", parent: versionFD)
        defer { close(assetsFD) }
        var assets: [RecipePackEmbeddedAsset] = []
        var total: Int64 = 0
        for descriptor in manifest.supportAssets {
            try Task.checkCancellation()
            let (next, overflow) = total.addingReportingOverflow(descriptor.byteCount)
            guard descriptor.byteCount >= 0, descriptor.byteCount <= RecipePackVerifier.maximumAssetBytes,
                  !overflow, next <= RecipePackVerifier.maximumTotalAssetBytes else {
                throw RecipePackError.archiveTooLarge
            }
            let bytes = try read(descriptor.relativePath.rawValue, parent: assetsFD,
                                 maximum: Int(descriptor.byteCount))
            guard bytes.count == descriptor.byteCount,
                  RecipePackVerifier.sha256(bytes) == descriptor.sha256 else {
                throw RecipePackError.supportAssetInvalid(descriptor.relativePath.rawValue)
            }
            assets.append(.init(relativePath: descriptor.relativePath, data: bytes))
            total = next
        }
        guard total == record.supportAssetBytes,
              try directorySeal(versionFD, owned: true) == versionSeal,
              try directorySeal(rootFD, owned: true) == rootSeal,
              root.resolvingSymlinksInPath().standardizedFileURL == canonicalRoot else {
            throw LocalRecipeTrustError.invalidApproval
        }
        let freshRoot = try openAbsoluteDirectory(canonicalRoot)
        defer { close(freshRoot) }
        guard try directorySeal(freshRoot, owned: true) == rootSeal else {
            throw LocalRecipeTrustError.invalidApproval
        }
        let freshPack = try openDirectory(record.packID, parent: freshRoot)
        defer { close(freshPack) }
        let freshVersion = try openDirectory(record.version.description, parent: freshPack)
        defer { close(freshVersion) }
        guard try directorySeal(freshVersion, owned: true) == versionSeal else {
            throw LocalRecipeTrustError.invalidApproval
        }
        try Task.checkCancellation()
        return RecipePackArchive(canonicalManifest: manifestBytes, manifestSHA256: digest,
            signatureAlgorithm: trust.signatureAlgorithm, keyID: trust.keyID,
            signature: signature, assets: assets)
    }

    private struct Seal: Equatable {
        let device: dev_t
        let inode: ino_t
        let mode: mode_t
        let owner: uid_t
        let links: nlink_t
        let size: off_t
        let modifiedSeconds: Int
        let modifiedNanos: Int
        let changedSeconds: Int
        let changedNanos: Int

        init(_ value: stat) {
            device = value.st_dev; inode = value.st_ino; mode = value.st_mode
            owner = value.st_uid; links = value.st_nlink; size = value.st_size
            modifiedSeconds = value.st_mtimespec.tv_sec; modifiedNanos = value.st_mtimespec.tv_nsec
            changedSeconds = value.st_ctimespec.tv_sec; changedNanos = value.st_ctimespec.tv_nsec
        }
    }

    private func owned(_ metadata: stat) -> Bool {
        (metadata.st_uid == expectedOwner || alternateOwner == metadata.st_uid)
            && metadata.st_mode & 0o077 == 0
    }

    private func directorySeal(_ descriptor: Int32, owned requireOwner: Bool) throws -> Seal {
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFDIR,
              !requireOwner || owned(metadata) else { throw LocalRecipeTrustError.invalidApproval }
        return Seal(metadata)
    }

    private func openAbsoluteDirectory(_ url: URL) throws -> Int32 {
        var current = open("/", O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW)
        guard current >= 0 else { throw LocalRecipeTrustError.invalidApproval }
        do {
            for component in url.pathComponents.dropFirst() {
                let next = openat(current, component, O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW)
                guard next >= 0 else { throw LocalRecipeTrustError.invalidApproval }
                close(current)
                current = next
                _ = try directorySeal(current, owned: false)
            }
            return current
        } catch {
            close(current)
            throw error
        }
    }

    private func openDirectory(_ name: String, parent: Int32) throws -> Int32 {
        let descriptor = openat(parent, name, O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW)
        guard descriptor >= 0 else { throw LocalRecipeTrustError.invalidApproval }
        do { _ = try directorySeal(descriptor, owned: true); return descriptor }
        catch { close(descriptor); throw error }
    }

    private func read(_ path: String, parent: Int32, maximum: Int) throws -> Data {
        try Task.checkCancellation()
        let relative = try ManagedRelativePath(path)
        let parts = relative.rawValue.split(separator: "/").map(String.init)
        guard maximum >= 0, let filename = parts.last else { throw LocalRecipeTrustError.invalidApproval }
        var directories: [Int32] = []
        defer { for descriptor in directories.reversed() { close(descriptor) } }
        var directory = parent
        for component in parts.dropLast() {
            directory = try openDirectory(component, parent: directory)
            directories.append(directory)
        }
        let descriptor = openat(directory, filename, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { throw LocalRecipeTrustError.invalidApproval }
        defer { close(descriptor) }
        var before = stat()
        guard fstat(descriptor, &before) == 0, before.st_mode & S_IFMT == S_IFREG,
              before.st_nlink == 1, owned(before), before.st_size >= 0,
              before.st_size <= maximum else { throw LocalRecipeTrustError.invalidApproval }
        var bytes = Data(count: Int(before.st_size))
        try bytes.withUnsafeMutableBytes { buffer in
            var count = 0
            while count < buffer.count {
                try Task.checkCancellation()
                let readCount = pread(descriptor, buffer.baseAddress!.advanced(by: count), buffer.count - count, off_t(count))
                if readCount < 0 && errno == EINTR { continue }
                guard readCount > 0 else { throw LocalRecipeTrustError.invalidApproval }
                count += readCount
            }
        }
        var after = stat()
        guard fstat(descriptor, &after) == 0, Seal(before) == Seal(after) else {
            throw LocalRecipeTrustError.invalidApproval
        }
        let fresh = openat(directory, filename, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fresh >= 0 else { throw LocalRecipeTrustError.invalidApproval }
        defer { close(fresh) }
        var current = stat()
        guard fstat(fresh, &current) == 0, Seal(before) == Seal(current) else {
            throw LocalRecipeTrustError.invalidApproval
        }
        return bytes
    }
}
