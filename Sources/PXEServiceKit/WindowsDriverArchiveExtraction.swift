import Darwin
import Foundation
import PXECore

public enum WindowsDriverArchiveFormat: String, Codable, Hashable, Sendable { case zip, cab }

public struct WindowsDriverArchivePreparationRequest: Sendable {
    public let sourceURL: URL
    public let expectedSHA256: String
    public let format: WindowsDriverArchiveFormat
    public init(sourceURL: URL, expectedSHA256: String, format: WindowsDriverArchiveFormat) {
        self.sourceURL = sourceURL; self.expectedSHA256 = expectedSHA256; self.format = format
    }
}

public struct WindowsDriverExtractionTools: Codable, Hashable, Sendable {
    public let cabinetDLLSHA256: String
    public let setupAPIDLLSHA256: String
    public init(cabinetDLLSHA256: String, setupAPIDLLSHA256: String) {
        self.cabinetDLLSHA256 = cabinetDLLSHA256; self.setupAPIDLLSHA256 = setupAPIDLLSHA256
    }
    func validate() throws {
        guard [cabinetDLLSHA256, setupAPIDLLSHA256].allSatisfy(WindowsServicingEncoding.isDigest) else {
            throw WindowsServicingError.unsupportedWorker
        }
    }
}

public struct WindowsDriverArchiveExtractionRequest: Codable, Hashable, Sendable {
    public let schemaVersion: Int
    public let jobID: UUID
    public let nonce: UUID
    public let input: WindowsServicingFile
    public let format: WindowsDriverArchiveFormat
    public let maximumFiles: Int
    public let maximumExpandedBytes: Int64
    public let maximumFileBytes: Int64
    public let maximumCompressionRatio: Int
    public let expiresAt: Int64
}

public struct WindowsDriverArchivePlanReview: Sendable {
    public let id: UUID
    public let request: WindowsDriverArchiveExtractionRequest
    public let requestSHA256: String
    public let sourceFilename: String
}

public struct WindowsDriverExtractionContext: Codable, Hashable, Sendable {
    public let challenge: WindowsServicingWorkerChallenge
    public let stack: WindowsServicingWorkerStack
    public let extractionTools: WindowsDriverExtractionTools
    public let expiresAt: Int64
}

public struct WindowsDriverExtractionPackage: Codable, Hashable, Sendable {
    public let inf: WindowsServicingFile
    public let catalog: WindowsServicingFile
    public let payload: [WindowsServicingFile]
    public let architecture: MachineArchitecture
    public let hardwareIDs: [String]
    public let decoratedOSConstraints: [String]
}

public struct WindowsDriverExtractionUnresolved: Codable, Hashable, Sendable {
    public let infRelativePath: String
    public let reason: String
}

public struct WindowsDriverExtractionInventory: Codable, Hashable, Sendable {
    public let packages: [WindowsDriverExtractionPackage]
    public let unresolved: [WindowsDriverExtractionUnresolved]
}

public struct WindowsDriverArchiveExtractionResult: Codable, Hashable, Sendable {
    public let challenge: WindowsServicingWorkerChallenge
    public let contextSHA256: String
    public let requestSHA256: String
    public let inputSHA256Before: String
    public let inputSHA256After: String
    public let extractionTools: WindowsDriverExtractionTools
    public let files: [WindowsServicingFile]
    public let inventory: WindowsDriverExtractionInventory
    public let requiresReview: Bool
}

public struct WindowsDriverExtractedSourceReview: Codable, Sendable, Identifiable {
    public let id: UUID
    public let request: WindowsDriverArchiveExtractionRequest
    public let result: WindowsDriverArchiveExtractionResult
    public let receiptSHA256: String
    public let workerPublicKeySHA256: String
}

/// Privately constructed authority from one immutable read-only source. ZIP/CAB
/// parsing and extraction run only at the independently enrolled Windows worker.
final class PreparedWindowsDriverArchive: @unchecked Sendable {
    static let maximumSourceBytes: Int64 = 1_024 * 1_024 * 1_024
    static let maximumExpandedBytes: Int64 = 4 * 1_024 * 1_024 * 1_024
    static let maximumFileBytes: Int64 = 512 * 1_024 * 1_024
    static let maximumFiles = 2_048
    let source: FileHandle
    let sourceURL: URL
    let sourceSeal: ReadOnlyISODescriptorVerifier.Seal
    let request: WindowsDriverArchiveExtractionRequest
    let requestSHA256: String
    private init(source: FileHandle, sourceURL: URL, sourceSeal: ReadOnlyISODescriptorVerifier.Seal,
                 request: WindowsDriverArchiveExtractionRequest, requestSHA256: String) {
        self.source = source; self.sourceURL = sourceURL; self.sourceSeal = sourceSeal
        self.request = request; self.requestSHA256 = requestSHA256
    }
    deinit { try? source.close() }
    static func prepare(_ input: WindowsDriverArchivePreparationRequest) async throws -> PreparedWindowsDriverArchive {
        guard input.sourceURL.isFileURL, WindowsServicingEncoding.isDigest(input.expectedSHA256) else {
            throw WindowsServicingError.invalidSelection
        }
        let fd = open(input.sourceURL.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw WindowsServicingError.unsafeSource }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var accepted = false; defer { if !accepted { try? handle.close() } }
        let seal = try ReadOnlyISODescriptorVerifier.seal(descriptor: fd, failureMessage: "Choose one regular ZIP or CAB file.")
        guard seal.byteCount > 0, seal.byteCount <= maximumSourceBytes else { throw WindowsServicingError.invalidSelection }
        var header = [UInt8](repeating: 0, count: 4)
        guard header.withUnsafeMutableBytes({ pread(fd, $0.baseAddress, 4, 0) }) == 4 else {
            throw WindowsServicingError.invalidSelection
        }
        switch input.format {
        case .zip:
            guard header == [0x50, 0x4b, 0x03, 0x04] else { throw WindowsServicingError.invalidSelection }
        case .cab:
            guard header == [0x4d, 0x53, 0x43, 0x46] else { throw WindowsServicingError.invalidSelection }
        }
        let verified = try await ReadOnlyISODescriptorVerifier.verify(descriptor: fd, expectedByteCount: seal.byteCount,
            expectedSHA256: input.expectedSHA256, label: "selected driver archive")
        let now = Int64(Date().timeIntervalSince1970)
        let request = WindowsDriverArchiveExtractionRequest(schemaVersion: 1, jobID: UUID(), nonce: UUID(),
            input: .init(relativePath: input.format == .zip ? "source.zip" : "source.cab",
                byteCount: verified.byteCount, sha256: input.expectedSHA256), format: input.format,
            maximumFiles: maximumFiles, maximumExpandedBytes: maximumExpandedBytes,
            maximumFileBytes: maximumFileBytes, maximumCompressionRatio: 100, expiresAt: now + 3_600)
        let prepared = PreparedWindowsDriverArchive(source: handle, sourceURL: input.sourceURL, sourceSeal: verified.seal,
            request: request, requestSHA256: try WindowsServicingEncoding.digest(request))
        try await prepared.reverify()
        accepted = true; return prepared
    }
    func reverify() async throws {
        try Task.checkCancellation()
        guard request.expiresAt > Int64(Date().timeIntervalSince1970) else { throw WindowsServicingError.deadlineExceeded }
        let fd = open(sourceURL.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw WindowsServicingError.sourceChanged }
        let named = FileHandle(fileDescriptor: fd, closeOnDealloc: true); defer { try? named.close() }
        guard try ReadOnlyISODescriptorVerifier.seal(descriptor: fd, failureMessage: "Driver archive path changed.") == sourceSeal,
              try ReadOnlyISODescriptorVerifier.seal(descriptor: source.fileDescriptor, failureMessage: "Driver archive changed.") == sourceSeal else {
            throw WindowsServicingError.sourceChanged
        }
        _ = try await ReadOnlyISODescriptorVerifier.verify(descriptor: source.fileDescriptor,
            expectedByteCount: request.input.byteCount, expectedSHA256: request.input.sha256, label: "unchanged driver archive")
    }
    var challenge: WindowsServicingWorkerChallenge {
        .init(jobID: request.jobID, nonce: request.nonce, manifestSHA256: requestSHA256)
    }
}

enum WindowsDriverArchiveEvidence {
    static let maximumPayloadBytes = 4 * 1_024 * 1_024
    static func validate(_ result: WindowsDriverArchiveExtractionResult, context: WindowsDriverExtractionContext,
                         request: WindowsDriverArchiveExtractionRequest) throws {
        guard request.schemaVersion == 1, request.maximumFiles == PreparedWindowsDriverArchive.maximumFiles,
              request.jobID != PXECoreContractIdentifiers.zeroUUID, request.nonce != PXECoreContractIdentifiers.zeroUUID,
              (1...PreparedWindowsDriverArchive.maximumSourceBytes).contains(request.input.byteCount),
              WindowsServicingEncoding.isDigest(request.input.sha256),
              request.input.relativePath == (request.format == .zip ? "source.zip" : "source.cab"),
              request.maximumExpandedBytes == PreparedWindowsDriverArchive.maximumExpandedBytes,
              request.maximumFileBytes == PreparedWindowsDriverArchive.maximumFileBytes,
              request.maximumCompressionRatio == 100,
              result.challenge.jobID == request.jobID, result.challenge.nonce == request.nonce,
              result.challenge == context.challenge,
              result.challenge.manifestSHA256 == (try WindowsServicingEncoding.digest(request)),
              result.requestSHA256 == result.challenge.manifestSHA256,
              result.contextSHA256 == (try WindowsServicingEncoding.digest(context)),
              result.inputSHA256Before == request.input.sha256, result.inputSHA256After == request.input.sha256,
              result.extractionTools == context.extractionTools, result.requiresReview,
              !result.files.isEmpty, result.files.count <= request.maximumFiles,
              result.inventory.packages.count + result.inventory.unresolved.count <= request.maximumFiles else {
            throw WindowsServicingError.invalidWorkerEvidence
        }
        var paths: Set<String> = []; var total: Int64 = 0
        for file in result.files {
            try validatePath(file.relativePath)
            guard paths.insert(file.relativePath.precomposedStringWithCanonicalMapping.lowercased()).inserted,
                  (0...request.maximumFileBytes).contains(file.byteCount), WindowsServicingEncoding.isDigest(file.sha256),
                  file.byteCount <= request.maximumExpandedBytes - total else { throw WindowsServicingError.invalidOutput }
            total += file.byteCount
        }
        guard total <= request.maximumExpandedBytes, total <= request.input.byteCount * Int64(request.maximumCompressionRatio) else {
            throw WindowsServicingError.invalidOutput
        }
        let files = Dictionary(uniqueKeysWithValues: result.files.map { ($0.relativePath, $0) })
        var infs: Set<String> = []
        for package in result.inventory.packages {
            let closure = [package.inf, package.catalog] + package.payload
            guard package.architecture == .x86_64, package.inf.relativePath.lowercased().hasSuffix(".inf"),
                  package.inf.byteCount > 0, package.catalog.byteCount > 0,
                  package.catalog.relativePath.lowercased().hasSuffix(".cat"),
                  infs.insert(package.inf.relativePath.lowercased()).inserted,
                  !package.payload.isEmpty, Set(closure.map(\.relativePath)).count == closure.count,
                  closure.allSatisfy({ files[$0.relativePath] == $0 }),
                  !package.hardwareIDs.isEmpty, package.hardwareIDs.count <= 256,
                  package.hardwareIDs.allSatisfy(validHardwareID),
                  Set(package.hardwareIDs).count == package.hardwareIDs.count,
                  package.decoratedOSConstraints.count <= 64,
                  package.decoratedOSConstraints.allSatisfy(WindowsServicingEncoding.boundedText) else {
                throw WindowsServicingError.invalidWorkerEvidence
            }
        }
        for item in result.inventory.unresolved {
            try validatePath(item.infRelativePath)
            guard files[item.infRelativePath] != nil, item.infRelativePath.lowercased().hasSuffix(".inf"),
                  infs.insert(item.infRelativePath.lowercased()).inserted, WindowsServicingEncoding.boundedText(item.reason) else {
                throw WindowsServicingError.invalidWorkerEvidence
            }
        }
        guard infs == Set(result.files.filter { $0.relativePath.lowercased().hasSuffix(".inf") }.map { $0.relativePath.lowercased() }) else {
            throw WindowsServicingError.invalidWorkerEvidence
        }
    }
    static func validatePath(_ value: String) throws {
        _ = try ManagedRelativePath(value)
        guard value.utf8.count <= 512, !value.contains("\\"), !value.contains(":"),
              value == value.precomposedStringWithCanonicalMapping else { throw WindowsServicingError.unsafeSource }
        for part in value.split(separator: "/") {
            let text = String(part); let stem = text.split(separator: ".").first?.uppercased() ?? ""
            guard !text.hasPrefix("."), !text.hasSuffix("."), !text.hasSuffix(" "),
                  !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || "<>\"|?*".unicodeScalars.contains($0) }),
                  !["CON", "PRN", "AUX", "NUL"].contains(stem),
                  !(1...9).contains(where: { stem == "COM\($0)" || stem == "LPT\($0)" }) else {
                throw WindowsServicingError.unsafeSource
            }
        }
    }
    private static func validHardwareID(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 160 && value == value.uppercased() &&
            value.unicodeScalars.allSatisfy { $0.isASCII && !$0.properties.isWhitespace && !CharacterSet.controlCharacters.contains($0) }
    }
}
