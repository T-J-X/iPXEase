import CryptoKit
import Darwin
import Foundation
import PXECore
import PXEServiceKit

enum StudioWindowsServicingFileKind: String, CaseIterable, Sendable {
    case knownHosts, publicKey, compatibilityPolicy, hardwareInventory

    var maximumByteCount: Int { self == .publicKey ? 2_048 : 128 * 1_024 }
}

/// Create synchronously when the file panel returns. Retain the selected grant
/// through the physical service call, including cancellation and its cleanup.
/// A false startAccess result is normal for an ordinary, already-readable URL.
final class StudioWindowsServicingSourceGrant: @unchecked Sendable {
    let url: URL
    private let lock = NSLock()
    private let didStartScope: Bool
    private var closeRequested = false
    private var activeReaders = 0
    private var didStopScope = false

    init(url: URL) {
        self.url = url
        didStartScope = url.startAccessingSecurityScopedResource()
    }

    var isClosed: Bool { lock.withLock { closeRequested } }

    /// Idempotent. A concurrent reader retains access until its descriptor work
    /// physically returns; closing does not revoke a scope underneath that work.
    func close() {
        let shouldStop = lock.withLock {
            closeRequested = true
            return claimScopeStopIfDrained()
        }
        if shouldStop { url.stopAccessingSecurityScopedResource() }
    }

    fileprivate func beginRead() throws {
        try lock.withLock {
            guard !closeRequested else { throw StudioWindowsServicingFileReviewError.closedGrant }
            activeReaders += 1
        }
    }

    fileprivate func endRead() {
        let shouldStop = lock.withLock {
            activeReaders -= 1
            return claimScopeStopIfDrained()
        }
        if shouldStop { url.stopAccessingSecurityScopedResource() }
    }

    // Called only while the lock is held.
    private func claimScopeStopIfDrained() -> Bool {
        guard closeRequested, activeReaders == 0, didStartScope, !didStopScope else { return false }
        didStopScope = true
        return true
    }

    deinit { close() }
}

struct StudioWindowsServicingReviewedFile: Sendable {
    let grant: StudioWindowsServicingSourceGrant
    var url: URL { grant.url }
    let kind: StudioWindowsServicingFileKind
    let sha256: String
    let byteCount: Int
    let summary: [String]
}

/// The format is the operator's selection, not a parsing or compatibility
/// verdict. The service and worker independently verify these exact bytes.
struct StudioWindowsDriverArchiveReviewedFile: Sendable {
    let grant: StudioWindowsServicingSourceGrant
    var url: URL { grant.url }
    let format: WindowsDriverArchiveFormat
    let sha256: String
    let byteCount: Int64
    let summary: [String]
}

enum StudioWindowsServicingFileReviewError: Error, LocalizedError, Equatable, Sendable {
    case closedGrant
    case unsafeSource
    case invalidSize(maximum: Int)
    case sourceChanged
    case invalidDocument(String)

    var errorDescription: String? {
        switch self {
        case .closedGrant: "Choose the file again; its access grant has ended."
        case .unsafeSource: "Choose a regular local file through its actual folders, without symbolic links."
        case .invalidSize(let maximum): "Choose a nonempty file no larger than \(maximum) bytes."
        case .sourceChanged: "The selected file or its path changed during review. Choose it again."
        case .invalidDocument(let message): message
        }
    }
}

/// Review does not enroll a host, authenticate a worker, write a file, or grant
/// driver trust. Enrollment and preparation re-read the reviewed digest.
enum StudioWindowsServicingReviewFiles {
    static let maximumArchiveByteCount: Int64 = 1_024 * 1_024 * 1_024

    /// Streams one regular, read-only source; never parses or extracts it.
    /// Admission and the source grant remain owned until descriptor work ends.
    @concurrent
    static func readArchive(
        grant: StudioWindowsServicingSourceGrant,
        format: WindowsDriverArchiveFormat
    ) async throws -> StudioWindowsDriverArchiveReviewedFile {
        try readArchiveSealed(grant: grant, format: format, afterChunk: nil, afterRead: nil)
    }

    /// Deterministic mutation and physical-reader lifetime seams for owned
    /// synthetic fixtures. Ordinary review never installs these observers.
    @concurrent
    static func readArchiveForTesting(
        grant: StudioWindowsServicingSourceGrant,
        format: WindowsDriverArchiveFormat,
        afterChunk: (@Sendable (Int64) throws -> Void)? = nil,
        afterRead: (@Sendable () throws -> Void)? = nil
    ) async throws -> StudioWindowsDriverArchiveReviewedFile {
        try readArchiveSealed(grant: grant, format: format, afterChunk: afterChunk, afterRead: afterRead)
    }

    private static func readArchiveSealed(
        grant: StudioWindowsServicingSourceGrant,
        format: WindowsDriverArchiveFormat,
        afterChunk: (@Sendable (Int64) throws -> Void)?,
        afterRead: (@Sendable () throws -> Void)?
    ) throws -> StudioWindowsDriverArchiveReviewedFile {
        try grant.beginRead()
        defer { grant.endRead() }
        try Task.checkCancellation()
        let opened = try openPath(grant.url)
        defer { Darwin.close(opened.descriptor) }
        let before = try fileSeal(opened.descriptor)
        guard before.byteCount > 0, before.byteCount <= maximumArchiveByteCount else {
            throw StudioWindowsServicingFileReviewError.invalidSize(maximum: Int(maximumArchiveByteCount))
        }
        var digest = SHA256()
        var byteCount: Int64 = 0
        var buffer = [UInt8](repeating: 0, count: 64 * 1_024)
        while byteCount <= before.byteCount {
            try Task.checkCancellation()
            // Read at most the admitted size plus one byte. Growth cannot turn
            // review into an unbounded transfer, even below the overall limit.
            let remaining = before.byteCount + 1 - byteCount
            let count = buffer.withUnsafeMutableBytes {
                Darwin.read(opened.descriptor, $0.baseAddress, min($0.count, Int(remaining)))
            }
            if count < 0, errno == EINTR { continue }
            guard count >= 0 else { throw StudioWindowsServicingFileReviewError.unsafeSource }
            if count == 0 { break }
            buffer.withUnsafeBytes {
                digest.update(bufferPointer: UnsafeRawBufferPointer(rebasing: $0.prefix(count)))
            }
            byteCount += Int64(count)
            try afterChunk?(byteCount)
        }
        guard byteCount == before.byteCount else {
            throw StudioWindowsServicingFileReviewError.sourceChanged
        }
        try afterRead?()
        try Task.checkCancellation()
        let reopened = try openPath(grant.url)
        defer { Darwin.close(reopened.descriptor) }
        guard try fileSeal(opened.descriptor) == before,
              try fileSeal(reopened.descriptor) == before,
              reopened.ancestors == opened.ancestors else {
            throw StudioWindowsServicingFileReviewError.sourceChanged
        }
        try Task.checkCancellation()
        guard !grant.isClosed else { throw StudioWindowsServicingFileReviewError.closedGrant }
        return StudioWindowsDriverArchiveReviewedFile(
            grant: grant,
            format: format,
            sha256: digest.finalize().map { String(format: "%02x", $0) }.joined(),
            byteCount: byteCount,
            summary: [
                "Selected \(format.rawValue.uppercased()) source: \(byteCount) bytes.",
                "SHA-256 binds the selected bytes; archive structure and extraction remain unchecked.",
                "Driver trust and hardware compatibility require independent checks.",
            ]
        )
    }

    @concurrent
    static func read(
        grant: StudioWindowsServicingSourceGrant,
        kind: StudioWindowsServicingFileKind
    ) async throws -> StudioWindowsServicingReviewedFile {
        try readSealed(grant: grant, kind: kind, afterRead: nil)
    }

    /// A deterministic replacement seam for synthetic source-seal regressions;
    /// ordinary review always calls the overload above without an observer.
    @concurrent
    static func readForTesting(
        grant: StudioWindowsServicingSourceGrant,
        kind: StudioWindowsServicingFileKind,
        afterRead: @escaping @Sendable () throws -> Void
    ) async throws -> StudioWindowsServicingReviewedFile {
        try readSealed(grant: grant, kind: kind, afterRead: afterRead)
    }

    private static func readSealed(
        grant: StudioWindowsServicingSourceGrant,
        kind: StudioWindowsServicingFileKind,
        afterRead: (@Sendable () throws -> Void)?
    ) throws -> StudioWindowsServicingReviewedFile {
        try grant.beginRead()
        defer { grant.endRead() }
        try Task.checkCancellation()
        let opened = try openPath(grant.url)
        defer { Darwin.close(opened.descriptor) }
        let before = try fileSeal(opened.descriptor)
        guard before.byteCount > 0, before.byteCount <= kind.maximumByteCount else {
            throw StudioWindowsServicingFileReviewError.invalidSize(maximum: kind.maximumByteCount)
        }
        var bytes = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while bytes.count <= kind.maximumByteCount {
            try Task.checkCancellation()
            // One extra byte detects growth without an unbounded readToEnd.
            let remaining = kind.maximumByteCount + 1 - bytes.count
            let count = buffer.withUnsafeMutableBytes {
                Darwin.read(opened.descriptor, $0.baseAddress, min($0.count, remaining))
            }
            if count < 0, errno == EINTR { continue }
            guard count >= 0 else { throw StudioWindowsServicingFileReviewError.unsafeSource }
            if count == 0 { break }
            bytes.append(contentsOf: buffer.prefix(count))
        }
        guard bytes.count == before.byteCount, bytes.count <= kind.maximumByteCount else {
            throw StudioWindowsServicingFileReviewError.sourceChanged
        }
        try afterRead?()
        try Task.checkCancellation()
        let summary = try review(bytes, kind: kind)
        let reopened = try openPath(grant.url)
        defer { Darwin.close(reopened.descriptor) }
        guard try fileSeal(opened.descriptor) == before,
              try fileSeal(reopened.descriptor) == before,
              reopened.ancestors == opened.ancestors else {
            throw StudioWindowsServicingFileReviewError.sourceChanged
        }
        try Task.checkCancellation()
        guard !grant.isClosed else { throw StudioWindowsServicingFileReviewError.closedGrant }
        return StudioWindowsServicingReviewedFile(
            grant: grant,
            kind: kind,
            sha256: SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined(),
            byteCount: bytes.count,
            summary: summary
        )
    }

    private struct PathIdentity: Equatable {
        let device: Int32
        let inode: UInt64
        let mode: UInt16
        let user: UInt32
        let group: UInt32
        let flags: UInt32

        init(_ metadata: stat) {
            device = metadata.st_dev; inode = metadata.st_ino
            mode = metadata.st_mode; user = metadata.st_uid
            group = metadata.st_gid; flags = metadata.st_flags
        }
    }

    private struct FileSeal: Equatable {
        let identity: PathIdentity
        let byteCount: Int64
        let linkCount: UInt16
        let generation: UInt32
        let modifiedSeconds: Int
        let modifiedNanoseconds: Int
        let changedSeconds: Int
        let changedNanoseconds: Int
        let birthSeconds: Int
        let birthNanoseconds: Int
    }

    private struct OpenedPath {
        let descriptor: Int32
        let ancestors: [PathIdentity]
    }

    private static func openPath(_ url: URL) throws -> OpenedPath {
        guard url.isFileURL, url.path.hasPrefix("/"), !url.path.utf8.contains(0),
              url.host == nil || url.host == "" || url.host == "localhost",
              url.query == nil, url.fragment == nil else {
            throw StudioWindowsServicingFileReviewError.unsafeSource
        }
        let components = url.pathComponents.filter { $0 != "/" }
        guard let name = components.last, components.count <= 128,
              components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && $0.utf8.count <= 255 }) else {
            throw StudioWindowsServicingFileReviewError.unsafeSource
        }
        let directoryFlags = O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK
        var parent = Darwin.open("/", directoryFlags)
        guard parent >= 0 else { throw StudioWindowsServicingFileReviewError.unsafeSource }
        defer { Darwin.close(parent) }
        var ancestors = [try directoryIdentity(parent)]
        for component in components.dropLast() {
            try Task.checkCancellation()
            let next = Darwin.openat(parent, component, directoryFlags)
            guard next >= 0 else { throw StudioWindowsServicingFileReviewError.unsafeSource }
            Darwin.close(parent)
            parent = next
            ancestors.append(try directoryIdentity(parent))
        }
        let descriptor = Darwin.openat(parent, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard descriptor >= 0 else { throw StudioWindowsServicingFileReviewError.unsafeSource }
        do {
            _ = try fileSeal(descriptor)
            return OpenedPath(descriptor: descriptor, ancestors: ancestors)
        } catch {
            Darwin.close(descriptor)
            throw error
        }
    }

    private static func directoryIdentity(_ descriptor: Int32) throws -> PathIdentity {
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFDIR else {
            throw StudioWindowsServicingFileReviewError.unsafeSource
        }
        return PathIdentity(metadata)
    }

    private static func fileSeal(_ descriptor: Int32) throws -> FileSeal {
        var metadata = stat()
        let flags = fcntl(descriptor, F_GETFL)
        guard flags >= 0, flags & O_ACCMODE == O_RDONLY,
              fstat(descriptor, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFREG else {
            throw StudioWindowsServicingFileReviewError.unsafeSource
        }
        return FileSeal(
            identity: PathIdentity(metadata), byteCount: metadata.st_size,
            linkCount: metadata.st_nlink, generation: metadata.st_gen,
            modifiedSeconds: metadata.st_mtimespec.tv_sec, modifiedNanoseconds: metadata.st_mtimespec.tv_nsec,
            changedSeconds: metadata.st_ctimespec.tv_sec, changedNanoseconds: metadata.st_ctimespec.tv_nsec,
            birthSeconds: metadata.st_birthtimespec.tv_sec, birthNanoseconds: metadata.st_birthtimespec.tv_nsec
        )
    }

    private static func review(_ bytes: Data, kind: StudioWindowsServicingFileKind) throws -> [String] {
        switch kind {
        case .knownHosts:
            guard let text = String(data: bytes, encoding: .utf8),
                  text.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) || [9, 10, 13].contains($0.value) }) else {
                throw StudioWindowsServicingFileReviewError.invalidDocument("Choose a UTF-8 SSH host-key file without binary or control bytes.")
            }
            let entries = text.split(whereSeparator: { $0.isNewline }).filter {
                let line = $0.trimmingCharacters(in: .whitespaces)
                return !line.isEmpty && !line.hasPrefix("#")
            }
            guard !entries.isEmpty else {
                throw StudioWindowsServicingFileReviewError.invalidDocument("The host-key file has no entries to review.")
            }
            return ["Imported host-key entries: \(entries.count).", "Host-key matching and worker identity are checked before servicing."]
        case .publicKey:
            guard bytes.count == 32 || isDERSequence(bytes) else {
                throw StudioWindowsServicingFileReviewError.invalidDocument("Choose raw 32-byte Ed25519 public-key data or DER public-key data. PEM text is not supported.")
            }
            return [bytes.count == 32 ? "Raw 32-byte public-key data selected." : "DER public-key data selected.",
                    "The fingerprint identifies these exact bytes. Enrollment checks the selected algorithm and key validity."]
        case .compatibilityPolicy:
            let policy = try decode(WindowsServicingCompatibilityPolicy.self, bytes: bytes, label: "compatibility policy")
            guard policy.schemaVersion == 1, (1...8).contains(policy.approvedStacks.count),
                  Set(policy.approvedStacks).count == policy.approvedStacks.count else {
                throw StudioWindowsServicingFileReviewError.invalidDocument("Use a schema-1 compatibility policy containing one to eight distinct reviewed worker stacks.")
            }
            for stack in policy.approvedStacks {
                guard stack.hostArchitecture == .x86_64, stack.targetArchitecture == .x86_64,
                      [stack.hostOSBuild, stack.adkVersion, stack.winPEVersion, stack.dismVersion].allSatisfy(boundedText),
                      [stack.dismExecutableSHA256, stack.dismAPISHA256, stack.signToolSHA256,
                       stack.patchEvidenceSHA256, stack.compatibilityReviewSHA256].allSatisfy(isDigest) else {
                    throw StudioWindowsServicingFileReviewError.invalidDocument("Each compatibility row needs exact x64 host and target builds, tool versions, and lowercase SHA-256 evidence digests.")
                }
            }
            return ["Imported compatibility rows: \(policy.approvedStacks.count)."] + policy.approvedStacks.enumerated().map {
                "Row \($0.offset + 1): host \($0.element.hostOSBuild); ADK \($0.element.adkVersion); WinPE \($0.element.winPEVersion); DISM \($0.element.dismVersion)."
            } + ["These configured rows are matched against signed worker evidence; importing a policy does not qualify a worker."]
        case .hardwareInventory:
            let inventory = try decode(WindowsDriverTargetInventory.self, bytes: bytes, label: "hardware inventory")
            guard inventory.architecture == .x86_64, boundedText(inventory.operatingSystem),
                  (1...256).contains(inventory.hardwareIDs.count),
                  inventory.hardwareIDs.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 160 && $0.unicodeScalars.allSatisfy {
                      $0.isASCII && !$0.properties.isWhitespace && !CharacterSet.controlCharacters.contains($0)
                  } }),
                  Set(inventory.hardwareIDs.map { $0.uppercased() }).count == inventory.hardwareIDs.count else {
                throw StudioWindowsServicingFileReviewError.invalidDocument("Use an x64 hardware inventory with an OS label and one to 256 distinct bounded hardware IDs.")
            }
            return ["Imported hardware evidence; no physical inspection has been performed.",
                    "Architecture: \(inventory.architecture.rawValue). OS: \(inventory.operatingSystem).",
                    "Hardware IDs: \(inventory.hardwareIDs.count)."]
        }
    }

    private static func decode<T: Decodable>(_ type: T.Type, bytes: Data, label: String) throws -> T {
        do { return try JSONDecoder().decode(type, from: bytes) }
        catch { throw StudioWindowsServicingFileReviewError.invalidDocument("The selected \(label) is not a supported JSON document.") }
    }

    private static func boundedText(_ value: String) -> Bool {
        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && value.utf8.count <= 512
            && value.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
    }

    private static func isDigest(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    // Only the outer canonical DER envelope is admitted here. Key algorithm,
    // RSA modulus size and cryptographic validity remain backend checks.
    private static func isDERSequence(_ data: Data) -> Bool {
        let bytes = Array(data)
        guard bytes.count >= 3, bytes[0] == 0x30 else { return false }
        let firstLength = Int(bytes[1])
        if firstLength < 128 { return firstLength > 0 && firstLength + 2 == bytes.count }
        let count = firstLength & 0x7f
        guard (1...2).contains(count), bytes.count > 2 + count, bytes[2] != 0 else { return false }
        let length = bytes[2..<(2 + count)].reduce(0) { ($0 << 8) | Int($1) }
        return length >= 128 && (count == 1 || length >= 256) && length + 2 + count == bytes.count
    }
}
