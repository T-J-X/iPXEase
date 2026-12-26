import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Source-bound prepared Windows recognition evidence")
struct VerifiedWindowsRecognitionEvidenceTests {
    @Test("Verified UDF Windows facts reach recognition without invented ISO9660 paths")
    func verifiedUDFFacts() async throws {
        let fixture = try await RecognitionSourceFixture.make(bytes: recognitionUDFBytes())
        defer { fixture.close() }
        let before = try Data(contentsOf: fixture.source)
        let bundle = try fixture.extract(filename: "misleading-ubuntu-arm64.iso")
        let facts = try #require(bundle.windowsInspection)
        #expect(!bundle.iso9660)
        #expect(bundle.windowsMedia == .none)
        #expect(bundle.efiFiles.isEmpty && bundle.interestingFiles.isEmpty)
        #expect(bundle.kernelCandidates.isEmpty && bundle.initrdCandidates.isEmpty)
        #expect(!bundle.elTorito.bios && !bundle.elTorito.uefi)
        #expect(facts.sourceSHA256 == fixture.verification.sha256)
        #expect(facts.sourceByteCount == fixture.verification.byteCount)
        #expect(facts.architecture == .x86_64)
        #expect(facts.installBuild == 26_300 && facts.setupBuild == 26_100)
        #expect(facts.language == "en-US")
        #expect(facts.editions == ["Windows 11 Enterprise", "Windows 11 IoT Enterprise"])
        #expect(bundle.validEvidenceIDs.contains("ev_windows_wim_inspection"))
        #expect(try Data(contentsOf: fixture.source) == before)
        #expect(fixture.image.state == .ready)
    }

    @Test("Existing ISO9660 evidence stays intact and its Linux conflict vetoes WIM advice")
    func parserEvidenceNotReplaced() async throws {
        let fixture = try await RecognitionSourceFixture.make(bytes: ISO9660FixtureBuilder.makeStandardsShapedISO().image)
        defer { fixture.close() }
        let parser = try ISOEvidenceBundleExtractor.extract(from: fixture.handle,
            filename: "fixture.iso", byteCount: fixture.verification.byteCount)
        let bundle = try fixture.extract()
        var expected = parser
        expected.windowsInspection = bundle.windowsInspection
        #expect(bundle == expected)
        #expect(bundle.windowsInspection != nil)
        let verdict = GemmaEvidenceVerdict(family: .windows, architecture: .x86_64, confidence: 0.9)
        #expect(LocalModelVerdictGrounding.validate(verdict, against: bundle) == .abstained(.conflictingFamilyEvidence))
    }

    @Test("A stale digest, image identity or integrity record refuses before evidence is exposed",
          arguments: RecognitionCatalogChange.allCases)
    private func staleCatalogFacts(change: RecognitionCatalogChange) async throws {
        let fixture = try await RecognitionSourceFixture.make(bytes: recognitionUDFBytes())
        defer { fixture.close() }
        var image = fixture.image
        switch change {
        case .inspectionDigest: image.classification.windowsMedia?.inspectedSource?.inspectionSHA256 = String(repeating: "c", count: 64)
        case .edition: image.classification.windowsMedia?.editions = ["Changed edition"]
        case .setupBuild: image.classification.windowsMedia?.bootBuild = 26_300
        case .sourceDigest: image.sha256 = String(repeating: "d", count: 64)
        case .byteCount: image.byteCount += 1
        case .integrity: image.sourceIntegrityState = .unverified
        case .architecture: image.classification.architecture = .arm64
        }
        #expect(throws: ServiceError.self) {
            try VerifiedWindowsRecognitionEvidence.extract(from: fixture.handle,
                filename: "fixture.iso", image: image, verification: fixture.verification)
        }
    }

    @Test("Metadata-only verification cannot supply WIM evidence")
    func missingPhysicalDigest() async throws {
        let fixture = try await RecognitionSourceFixture.make(bytes: recognitionUDFBytes())
        defer { fixture.close() }
        let metadataOnly = ReadOnlyISODescriptorVerifier.Verification(sha256: nil,
            byteCount: fixture.verification.byteCount, seal: fixture.verification.seal)
        #expect(throws: ServiceError.self) {
            try VerifiedWindowsRecognitionEvidence.extract(from: fixture.handle,
                filename: "fixture.iso", image: fixture.image, verification: metadataOnly)
        }
    }

    @Test("The same descriptor seal must still match after its earlier hash")
    func descriptorChangedAfterVerification() async throws {
        let fixture = try await RecognitionSourceFixture.make(bytes: recognitionUDFBytes())
        defer { fixture.close() }
        let writer = try FileHandle(forWritingTo: fixture.source)
        defer { try? writer.close() }
        try writer.write(contentsOf: Data([1]))
        #expect(throws: ServiceError.self) { try fixture.extract() }
    }

    @Test("A writable handle or another descriptor cannot reuse an earlier verification", arguments: [false, true])
    func mismatchedDescriptor(writable: Bool) async throws {
        let fixture = try await RecognitionSourceFixture.make(bytes: recognitionUDFBytes())
        defer { fixture.close() }
        let handle: FileHandle
        if writable {
            handle = try FileHandle(forUpdating: fixture.source)
        } else {
            let copy = fixture.root.appendingPathComponent("different-descriptor.iso")
            try FileManager.default.copyItem(at: fixture.source, to: copy)
            handle = try FileHandle(forReadingFrom: copy)
        }
        defer { try? handle.close() }
        #expect(throws: ServiceError.self) {
            try VerifiedWindowsRecognitionEvidence.extract(from: handle,
                filename: "fixture.iso", image: fixture.image, verification: fixture.verification)
        }
    }

    @Test("Unbound catalog Windows metadata does not enable UDF fallback")
    func noInspectionAuthority() async throws {
        let fixture = try await RecognitionSourceFixture.make(bytes: recognitionUDFBytes())
        defer { fixture.close() }
        var image = fixture.image
        image.classification.windowsMedia?.inspectedSource = nil
        #expect(throws: ISOEvidenceBundleExtractor.ExtractionError.notISO9660) {
            try VerifiedWindowsRecognitionEvidence.extract(from: fixture.handle,
                filename: "windows.iso", image: image, verification: fixture.verification)
        }
    }

    @Test("Verified catalog facts do not turn random non-ISO bytes into a UDF image")
    func nonUDFFails() async throws {
        let fixture = try await RecognitionSourceFixture.make(bytes: Data(count: 256 * 2_048))
        defer { fixture.close() }
        #expect(throws: ISOEvidenceBundleExtractor.ExtractionError.notISO9660) { try fixture.extract() }
    }

    @Test("Malformed ISO9660 metadata remains an error even with WIM facts and UDF markers")
    func malformedISOIsNotFallback() async throws {
        var bytes = ISO9660FixtureBuilder.makeStandardsShapedISO().image
        // Invalid both-endian logical block size; this is a parser failure,
        // not absence of ISO9660 support.
        bytes[16 * 2_048 + 128] = 0
        bytes[16 * 2_048 + 129] = 0
        insertRecognitionSequence(["BEA01", "NSR03", "TEA01"], firstSector: 20, into: &bytes)
        let fixture = try await RecognitionSourceFixture.make(bytes: bytes)
        defer { fixture.close() }
        #expect(throws: ISOEvidenceBundleExtractor.ExtractionError.malformedVolumeDescriptor) { try fixture.extract() }
    }

    @Test("UDF recognition is ordered, version checked and bounded", arguments: [
        (["BEA01", "NSR02", "TEA01"], true), (["BEA01", "NSR03", "TEA01"], true),
        (["NSR03", "BEA01", "TEA01"], false), (["BEA01", "NSR03"], false),
        (["BEA01", "BEA01", "NSR03", "TEA01"], false),
    ])
    func boundedUDFRecognition(identifiers: [String], recognized: Bool) async throws {
        var bytes = Data(count: 256 * 2_048)
        insertRecognitionSequence(identifiers, firstSector: 16, into: &bytes)
        let fixture = try await RecognitionSourceFixture.make(bytes: bytes)
        defer { fixture.close() }
        var reads: [ISOEvidenceBundleExtractor.ReadEvent] = []
        let observed = try ISOEvidenceBundleExtractor.hasUDFVolumeRecognitionSequence(
            from: fixture.handle, byteCount: fixture.verification.byteCount,
            readObserver: { reads.append($0) })
        #expect(observed == recognized)
        #expect(reads.count == 1)
        #expect(reads.first?.offset == 16 * 2_048)
        #expect(reads.reduce(0, { $0 + $1.actualByteCount }) <= ISOEvidenceBundleExtractor.maximumHeaderBytes)
        #expect(reads.allSatisfy { $0.offset + UInt64($0.requestedByteCount) <= UInt64(ISOEvidenceBundleExtractor.maximumHeaderBytes) })
        if recognized {
            bytes[16 * 2_048 + 6] = 0
            let invalid = try await RecognitionSourceFixture.make(bytes: bytes)
            defer { invalid.close() }
            #expect(try !ISOEvidenceBundleExtractor.hasUDFVolumeRecognitionSequence(
                from: invalid.handle, byteCount: invalid.verification.byteCount))
        }
    }
}

private enum RecognitionCatalogChange: CaseIterable, Sendable {
    case inspectionDigest, edition, setupBuild, sourceDigest, byteCount, integrity, architecture
}

/// Synthetic binding fixtures exercise admission, not WIM parsing or useful
/// output from the real provider. Source verification hashes these exact bytes.
private struct RecognitionSourceFixture {
    let root: URL
    let source: URL
    let handle: FileHandle
    let verification: ReadOnlyISODescriptorVerifier.Verification
    let image: ManagedBootImage

    static func make(bytes: Data) async throws -> Self {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("RecognitionEvidence-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        do {
            let source = root.appendingPathComponent("fixture.iso")
            try bytes.write(to: source)
            let handle = try FileHandle(forReadingFrom: source)
            do {
                let verification = try await ReadOnlyISODescriptorVerifier.verify(
                    descriptor: handle.fileDescriptor, label: "synthetic recognition source")
                let digest = try #require(verification.sha256)
                let requiredFiles = ["boot/bcd", "boot/boot.sdi", "efi/boot/bootx64.efi", "setup.exe",
                    "sources/boot.wim", "sources/install.wim", "sources/setuphost.exe"].map { path in
                    WindowsMediaQualification.RequiredFile(relativePath: path,
                        byteCount: path.hasSuffix(".wim") ? 208 : 256,
                        sha256: path.hasSuffix(".wim") ? nil : String(repeating: "b", count: 64))
                }
                var metadata = WindowsMediaMetadata(
                    qualificationID: WindowsMediaQualificationResolver.inspectionIDPrefix + digest,
                    build: 26_300, servicingBuild: 9_457, language: "en-US", bootIndex: 2,
                    editions: ["Windows 11 Enterprise", "Windows 11 IoT Enterprise"],
                    bootBuild: 26_100, bootServicingBuild: 1_234)
                metadata.inspectedSource = try WindowsMediaQualificationResolver.recordInspection(
                    metadata: metadata, isoSHA256: digest, isoByteCount: verification.byteCount,
                    requiredFiles: requiredFiles, supportedFirmware: [.bios, .uefiX64])
                let descriptor = WindowsMediaQualification(isoSHA256: digest, isoByteCount: verification.byteCount,
                    displayName: "Windows inspection fixture", metadata: metadata, requiredFiles: requiredFiles)
                let image = ManagedBootImage(id: UUID(), originalFilename: "fixture.iso", storedFilename: "fixture.iso",
                    byteCount: verification.byteCount, sha256: digest, importedAt: Date(),
                    classification: descriptor.classification(recipeID: WindowsMediaQualificationResolver.inspectedRecipeID),
                    state: .ready, sourceIntegrityState: .verified,
                    sourceIntegrity: .init(byteCount: verification.byteCount, sha256: digest))
                try #require(WindowsMediaQualificationResolver.resolve(image: image, historicalQualifications: []) != nil)
                return Self(root: root, source: source, handle: handle, verification: verification, image: image)
            } catch { try? handle.close(); throw error }
        } catch { try? FileManager.default.removeItem(at: root); throw error }
    }

    func extract(filename: String = "fixture.iso") throws -> ISOEvidenceBundle {
        try VerifiedWindowsRecognitionEvidence.extract(from: handle, filename: filename,
            image: image, verification: verification)
    }

    func close() {
        try? handle.close()
        try? FileManager.default.removeItem(at: root)
    }
}

private func recognitionUDFBytes() -> Data {
    var bytes = Data(count: 256 * 2_048)
    insertRecognitionSequence(["BEA01", "NSR03", "TEA01"], firstSector: 16, into: &bytes)
    return bytes
}

private func insertRecognitionSequence(_ identifiers: [String], firstSector: Int, into bytes: inout Data) {
    for (index, identifier) in identifiers.enumerated() {
        let offset = (firstSector + index) * 2_048
        bytes[offset] = 0
        bytes.replaceSubrange((offset + 1)..<(offset + 6), with: Data(identifier.utf8))
        bytes[offset + 6] = 1
    }
}
