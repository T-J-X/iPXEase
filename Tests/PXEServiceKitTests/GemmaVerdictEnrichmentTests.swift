import Foundation
import Testing
import PXECore
@testable import PXEServiceKit

@Suite("Gemma verdict enrichment seam", .serialized)
struct GemmaVerdictEnrichmentTests {
    // MARK: - Helpers

    private func bundle(
        bios: Bool = true,
        uefi: Bool = true,
        efiFiles: [String] = ["EFI/BOOT/BOOTX64.EFI"],
        volumeLabel: String = "UBUNTU 24.04.4 DESKTOP"
    ) -> ISOEvidenceBundle {
        ISOEvidenceBundle(
            filename: "ubuntu-24.04.4-desktop-amd64.iso",
            volumeLabel: volumeLabel,
            iso9660: true,
            elTorito: .init(bios: bios, uefi: uefi),
            efiFiles: efiFiles,
            interestingFiles: [".treeinfo": "family = Ubuntu"],
            observedStrings: ["Ubuntu", "treeinfo"]
        )
    }

    private func verdict(
        family: PXECore.OperatingSystemFamily = .ubuntu,
        architecture: MachineArchitecture = .x86_64,
        bootModes: Set<FirmwareMode> = [.uefiX64],
        kernelArguments: [String] = ["autoinstall", "quiet"],
        confidence: Double = 0.95,
        profileCompatibility: GemmaProfileCompatibility = .none,
        profileSuggestion: String? = "ubuntu-casper",
        evidence: String? = "volume label and treeinfo identify Ubuntu Server"
    ) -> GemmaEvidenceVerdict {
        GemmaEvidenceVerdict(
            family: family,
            edition: "Server",
            architecture: architecture,
            deploymentStyle: .serverInstaller,
            bootModes: bootModes,
            bootFramework: .casper,
            profileCompatibility: profileCompatibility,
            confidence: confidence,
            profileSuggestion: profileSuggestion,
            kernelArguments: kernelArguments,
            evidence: evidence,
            evidenceIDs: ["ev_volume_label"]
        )
    }

    private func classification(
        family: PXEServiceKit.OperatingSystemFamily = .unknown,
        architecture: ImageArchitecture = .unknown,
        kernelArguments: [String]? = nil,
        recommendation: String? = nil,
        observedFirmware: Set<FirmwareKind>? = nil
    ) -> ISOClassification {
        ISOClassification(
            family: family,
            displayName: "Deterministic display name",
            architecture: architecture,
            supportedFirmware: [.uefiX64],
            observedFirmware: observedFirmware,
            requiredRelativePaths: ["casper/vmlinuz"],
            recommendation: recommendation,
            kernelArguments: kernelArguments
        )
    }

    // MARK: - Merge engine

    @Test("the merge fills only fields the deterministic tier left unresolved")
    func mergeFillsUnresolvedFields() {
        let enriched = GemmaVerdictEnrichment.apply(
            verdict: verdict(),
            to: classification(),
            bundle: bundle()
        )
        #expect(enriched.family == .ubuntu)
        #expect(enriched.architecture == .x86_64)
        #expect(enriched.kernelArguments == ["autoinstall", "quiet"])
        #expect(enriched.recommendation?.contains("ubuntu-casper") == true)
        #expect(enriched.recommendation?.contains("Evidence:") == true)
        #expect(enriched.observedFirmware == [.uefiX64])
        // Deterministic-gated fields are never touched.
        #expect(enriched.supportedFirmware == [.uefiX64])
        #expect(enriched.requiredRelativePaths == ["casper/vmlinuz"])
        #expect(enriched.displayName == "Deterministic display name")
        // The applied verdict is projected onto the record for the UI.
        let assessment = enriched.gemmaAssessment
        #expect(assessment != nil)
        #expect(assessment?.confidence == 0.95)
        #expect(assessment?.suggestedFamily == .ubuntu)
        #expect(assessment?.suggestedArchitecture == .x86_64)
        #expect(assessment?.suggestedFirmwareModes == [.uefiX64])
        #expect(assessment?.suggestedKernelArguments == ["autoinstall", "quiet"])
        #expect(assessment?.suggestedEdition == "Server")
        #expect(assessment?.evidence == "volume label and treeinfo identify Ubuntu Server")
        #expect(assessment?.explanation == nil)
        #expect(assessment?.bootFramework == .casper)
        #expect(assessment?.deploymentStyle == .serverInstaller)
        // The fixture verdict carries no profile-compatibility fact, so the
        // host still flags the suggestion for review.
        #expect(assessment?.requiresUserReview == true)
        let filled = Set(assessment?.filledFields ?? [])
        #expect(filled.isSuperset(of: [
            "family", "architecture", "kernelArguments", "recommendation", "observedFirmware"
        ]))
    }

    @Test("a compatible high-confidence Gemma verdict recommends but never binds a signed recipe")
    func gemmaRecipeRecommendationRemainsAdvisory() {
        let enriched = GemmaVerdictEnrichment.apply(
            verdict: verdict(profileCompatibility: .high),
            to: classification(),
            bundle: bundle(),
            modelIdentity: "0123456789abcdef"
        )

        #expect(enriched.recipeID == nil)
        #expect(enriched.recipePackID == nil)
        #expect(enriched.recipePackVersion == nil)
        #expect(enriched.recipePackManifestSHA256 == nil)
        #expect(enriched.gemmaAssessment?.suggestedProfile == "ubuntu-casper")
        #expect(enriched.gemmaAssessment?.suggestedRecipeID == "org.pxestudio.ubuntu.lts")
        #expect(enriched.gemmaAssessment?.modelIdentity == "0123456789abcdef")
        #expect(enriched.gemmaAssessment?.requiresUserReview == false)
    }

    @Test("recipe suggestions abstain below confidence or against deterministic family authority")
    func gemmaRecipeRecommendationAbstainsSafely() {
        let probable = GemmaVerdictEnrichment.apply(
            verdict: verdict(confidence: 0.89, profileCompatibility: .high),
            to: classification(),
            bundle: bundle()
        )
        #expect(probable.gemmaAssessment?.suggestedRecipeID == nil)

        let conflicting = GemmaVerdictEnrichment.apply(
            verdict: verdict(profileCompatibility: .high),
            to: classification(family: .fedora),
            bundle: bundle()
        )
        #expect(conflicting.family == .fedora)
        #expect(conflicting.gemmaAssessment?.suggestedRecipeID == nil)
    }

    @Test("the deterministic family is never overridden by the model")
    func deterministicFamilyIsAuthoritative() {
        let enriched = GemmaVerdictEnrichment.apply(
            verdict: verdict(family: .fedora),
            to: classification(family: .ubuntu),
            bundle: bundle()
        )
        #expect(enriched.family == .ubuntu)
    }

    @Test("the deterministic architecture is never overridden by the model")
    func deterministicArchitectureIsAuthoritative() {
        let enriched = GemmaVerdictEnrichment.apply(
            verdict: verdict(architecture: .arm64),
            to: classification(architecture: .x86_64),
            bundle: bundle()
        )
        #expect(enriched.architecture == .x86_64)
    }

    @Test("existing deterministic kernel arguments are never replaced")
    func deterministicKernelArgumentsAreAuthoritative() {
        let enriched = GemmaVerdictEnrichment.apply(
            verdict: verdict(kernelArguments: ["nomodeset"]),
            to: classification(kernelArguments: ["autoinstall"]),
            bundle: bundle()
        )
        #expect(enriched.kernelArguments == ["autoinstall"])
    }

    @Test("below-threshold verdicts contribute nothing")
    func belowThresholdVerdictIsIgnored() {
        let original = classification()
        let enriched = GemmaVerdictEnrichment.apply(
            verdict: verdict(confidence: 0.4),
            to: original,
            bundle: bundle()
        )
        #expect(enriched == original)
        #expect(enriched.gemmaAssessment == nil)
    }

    @Test("the summary records only the fields the model actually filled")
    func assessmentTracksFilledFieldsHonestly() {
        // Everything except family is already resolved deterministically,
        // and the verdict carries no boot modes: only "family" may be filled.
        let enriched = GemmaVerdictEnrichment.apply(
            verdict: verdict(bootModes: []),
            to: classification(
                family: .unknown,
                architecture: .x86_64,
                kernelArguments: ["autoinstall"],
                recommendation: "Deterministic recommendation",
                observedFirmware: [.uefiX64]
            ),
            bundle: bundle(),
            modelIdentity: "abcdef0123456789"
        )
        let assessment = enriched.gemmaAssessment
        #expect(assessment != nil)
        #expect(assessment?.filledFields == ["family"])
        #expect(assessment?.suggestedFamily == .ubuntu)
        #expect(assessment?.suggestedArchitecture == nil)
        #expect(assessment?.suggestedFirmwareModes == nil)
        #expect(assessment?.suggestedKernelArguments == nil)
        #expect(assessment?.suggestedEdition == "Server")
        #expect(assessment?.modelIdentity == "abcdef0123456789")
        #expect(assessment?.confidence == 0.95)
    }

    @Test("legacy assessment rows decode without the draft-suggestion fields")
    func legacyAssessmentRowsDecodeTolerantly() throws {
        let legacyJSON = """
        {
          "suggestedFamily": "ubuntu",
          "bootFramework": "casper",
          "deploymentStyle": "serverInstaller",
          "confidence": 0.95,
          "requiresUserReview": true,
          "filledFields": ["family"],
          "modelIdentity": null
        }
        """
        let decoded = try JSONDecoder().decode(
            GemmaAssessmentSummary.self,
            from: Data(legacyJSON.utf8)
        )
        #expect(decoded.suggestedFamily == .ubuntu)
        #expect(decoded.suggestedFirmwareModes == nil)
        #expect(decoded.suggestedKernelArguments == nil)
        #expect(decoded.suggestedEdition == nil)
        #expect(decoded.explanation == nil)
        #expect(decoded.evidence == nil)
        #expect(decoded.suggestedProfile == nil)
        #expect(decoded.suggestedRecipeID == nil)
    }

    @Test("client sessions round-trip with and without a failure insight")
    func clientSessionRoundTripsFailureInsight() throws {
        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        let bare = try decoder.decode(
            ClientSession.self,
            from: Data(#"{"id":"9A2E1A16-3F7A-4B8A-9F2B-000000000001","client":{"macAddress":"00:11:22:33:44:55","architecture":"unknown"},"startedAt":0,"stage":"discovered","bytesTransferred":0,"events":[]}"#.utf8)
        )
        #expect(bare.failureInsight == nil)

        let insight = GemmaFailureVerdict(
            stage: .initramfs,
            failureClass: "rootfs-not-found",
            probableCause: "cannot locate live filesystem",
            remediations: [GemmaRankedRemediation(action: .verifyHTTPRootfsURL, confidence: 0.93)],
            confidence: 0.91,
            explanation: "The kernel and initrd were delivered; the rootfs was not found."
        )
        var withInsight = bare
        withInsight.failureInsight = insight
        let decoded = try decoder.decode(ClientSession.self, from: encoder.encode(withInsight))
        #expect(decoded.failureInsight?.stage == .initramfs)
        #expect(decoded.failureInsight?.failureClass == "rootfs-not-found")
        #expect(decoded.failureInsight?.remediations.first?.action == .verifyHTTPRootfsURL)
    }

    @Test("boot modes unsupported by parser facts are dropped before the merge")
    func parserContradictedBootModesAreDropped() {
        // The bundle has no BIOS El Torito entry: the validator must strip
        // legacyBIOS before the merge, so observedFirmware only gains uefiX64.
        let enriched = GemmaVerdictEnrichment.apply(
            verdict: verdict(bootModes: [.legacyBIOS, .uefiX64]),
            to: classification(),
            bundle: bundle(bios: false)
        )
        #expect(enriched.observedFirmware == [.uefiX64])
    }

    @Test("unsafe kernel arguments are filtered by the validator before the merge")
    func unsafeKernelArgumentsAreFiltered() {
        let enriched = GemmaVerdictEnrichment.apply(
            verdict: verdict(kernelArguments: ["autoinstall", "evil;rm -rf /"]),
            to: classification(),
            bundle: bundle()
        )
        #expect(enriched.kernelArguments == ["autoinstall"])
    }

    // MARK: - ManagedLibrary seam

    private final class UnknownFamilyClassifier: ISOClassifying, @unchecked Sendable {
        func classify(
            sourceFilename: String,
            mountedAt root: URL?
        ) async throws -> ISOClassification {
            guard root != nil else {
                return ISOClassification(family: .unknown, displayName: "")
            }
            return ISOClassification(
                family: .unknown,
                displayName: "Unresolved by deterministic rules",
                architecture: .unknown,
                supportedFirmware: [],
                requiredRelativePaths: [],
                kernelArguments: nil
            )
        }
    }

    private struct StubGemmaClassifier: GemmaEvidenceClassifying {
        let verdict: GemmaEvidenceVerdict?
        func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
            verdict
        }
    }

    private struct StubSourceMounting: DiskImageMounting {
        let mountPoint: URL

        func mountReadOnly(imageURL: URL) async throws -> MountedDiskImage {
            MountedDiskImage(
                deviceIdentifier: "disk5",
                mountPoint: mountPoint,
                sourceImageURL: imageURL
            )
        }

        func unmount(_ image: MountedDiskImage) async throws {}
    }

    private static let sector = ISOEvidenceBundleExtractor.sectorSize

    private static func pad(_ data: Data, to length: Int) -> Data {
        var result = data
        while result.count < length { result.append(0) }
        return result
    }

    private static func littleEndianUInt16(_ value: UInt16) -> Data {
        Data([UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF)])
    }

    private static func littleEndianUInt32(_ value: UInt32) -> Data {
        Data([
            UInt8(value & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 24) & 0xFF),
        ])
    }

    private static func directoryRecord(
        identifier: String,
        extent: UInt32,
        dataLength: Int64,
        isDirectory: Bool
    ) -> Data {
        var record = Data()
        let nameBytes = Data(identifier.utf8)
        let length = 33 + nameBytes.count
        record.append(UInt8(length))
        record.append(0)
        record.append(littleEndianUInt32(extent))
        record.append(littleEndianUInt32(extent))
        record.append(littleEndianUInt32(UInt32(dataLength)))
        record.append(littleEndianUInt32(UInt32(dataLength)))
        record.append(contentsOf: repeatElement(0, count: 7))
        record.append(isDirectory ? 0x02 : 0x00)
        record.append(0)
        record.append(0)
        record.append(littleEndianUInt16(1))
        record.append(littleEndianUInt16(1))
        record.append(UInt8(nameBytes.count))
        record.append(nameBytes)
        if length % 2 == 1 { record.append(0) }
        return record
    }

    /// Minimal ISO9660 image the extractor can parse: PVD + path table +
    /// root directory with an EFI/BOOT/BOOTX64.EFI layout.
    private static func makeISO() -> Data {
        var image = Data(count: sector * 32)

        var pvd = Data(count: sector)
        pvd[0] = 1
        pvd.replaceSubrange(1..<6, with: Data("CD001".utf8))
        pvd[6] = 1
        let label = Data("UBUNTU 24.04.4 DESKTOP".utf8)
        pvd.replaceSubrange(40..<(40 + label.count), with: label)
        pvd.replaceSubrange(40 + label.count..<72, with: Data(repeating: 0x20, count: 72 - 40 - label.count))
        pvd.replaceSubrange(128..<130, with: littleEndianUInt16(2_048))
        pvd.replaceSubrange(130..<132, with: Data([0x08, 0x00]))
        pvd.replaceSubrange(156..<158, with: littleEndianUInt16(10))
        pvd.replaceSubrange(158..<162, with: littleEndianUInt32(18))
        pvd.replaceSubrange(162..<166, with: Data([18, 0, 0, 0]))
        image.replaceSubrange(sector * 16..<sector * 17, with: pvd)

        var bootRecord = Data(count: sector)
        bootRecord[0] = 0
        bootRecord.replaceSubrange(1..<6, with: Data("CD001".utf8))
        bootRecord.replaceSubrange(7..<39, with: Data("EL TORITO SPECIFICATION".utf8))
        bootRecord.replaceSubrange(71..<74, with: littleEndianUInt32(20).prefix(3))
        image.replaceSubrange(sector * 17..<sector * 18, with: bootRecord)

        var pathTable = Data()
        pathTable.append(1)
        pathTable.append(0)
        pathTable.append(littleEndianUInt32(21))
        pathTable.append(littleEndianUInt16(1))
        pathTable.append(0)
        pathTable.append(0)
        pathTable.append(0)
        image.replaceSubrange(sector * 18..<sector * 19, with: pad(pathTable, to: sector))

        var catalogue = Data(count: sector)
        catalogue[0] = 0x01
        catalogue[1] = 0x00
        catalogue.replaceSubrange(4..<28, with: Data("PXEASE EL TORITO TEST".utf8))
        var checksum: UInt16 = 0
        for offset in stride(from: 0, to: 32, by: 2) {
            checksum = checksum &+ UInt16(catalogue[offset]) &+ UInt16(catalogue[offset + 1]) << 8
        }
        let correction = UInt16(truncatingIfNeeded: 0 &- checksum)
        catalogue[28] = UInt8(correction & 0xFF)
        catalogue[29] = UInt8((correction >> 8) & 0xFF)
        catalogue.replaceSubrange(32..<64, with: [
            0x90, 0x00, 1, 0, 4, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0,
        ])
        image.replaceSubrange(sector * 20..<sector * 21, with: catalogue)

        var rootDirectory = Data()
        rootDirectory.append(directoryRecord(identifier: "\u{0}", extent: 21, dataLength: Int64(sector), isDirectory: true))
        rootDirectory.append(directoryRecord(identifier: "\u{1}", extent: 21, dataLength: Int64(sector), isDirectory: true))
        rootDirectory.append(directoryRecord(identifier: "EFI", extent: 24, dataLength: Int64(sector), isDirectory: true))
        image.replaceSubrange(sector * 21..<sector * 22, with: pad(rootDirectory, to: sector))

        var efiDirectory = Data()
        efiDirectory.append(directoryRecord(identifier: "\u{0}", extent: 24, dataLength: Int64(sector), isDirectory: true))
        efiDirectory.append(directoryRecord(identifier: "\u{1}", extent: 24, dataLength: Int64(sector), isDirectory: true))
        efiDirectory.append(directoryRecord(identifier: "BOOT", extent: 27, dataLength: Int64(sector), isDirectory: true))
        image.replaceSubrange(sector * 24..<sector * 25, with: pad(efiDirectory, to: sector))

        var bootDirectory = Data()
        bootDirectory.append(directoryRecord(identifier: "\u{0}", extent: 27, dataLength: Int64(sector), isDirectory: true))
        bootDirectory.append(directoryRecord(identifier: "\u{1}", extent: 27, dataLength: Int64(sector), isDirectory: true))
        bootDirectory.append(directoryRecord(identifier: "BOOTX64.EFI", extent: 28, dataLength: 128, isDirectory: false))
        image.replaceSubrange(sector * 27..<sector * 28, with: pad(bootDirectory, to: sector))

        let efi = Data([0x4D, 0x5A])
        image.replaceSubrange(sector * 28..<sector * 28 + efi.count, with: efi)
        return image
    }

    private struct Fixture {
        let parentRoot: URL
        let libraryRoot: URL
        let observedISO: URL
        let source: LibrarySource
        let observation: DiscoveredLibraryImage
    }

    private static func makeFixture() async throws -> Fixture {
        let parentRoot = FileManager.default.temporaryDirectory.appendingPathComponent(
            "PXEGemmaEnrichmentTests-\(UUID().uuidString)",
            isDirectory: true
        )
        let libraryRoot = parentRoot.appendingPathComponent("Library", isDirectory: true)
        _ = try ManagedLibrary(root: libraryRoot, mounter: nil)

        let sourceRoot = parentRoot.appendingPathComponent("User ISOs", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceRoot, withIntermediateDirectories: true)
        let observedISO = sourceRoot.appendingPathComponent("ubuntu-24.04.4-desktop-amd64.iso")
        try makeISO().write(to: observedISO)
        let source = LibrarySource(
            id: UUID(),
            name: "Mounted-evidence ISOs",
            bookmarkData: try sourceObservationRuntimeBookmark(for: sourceRoot),
            folderDisplayHint: sourceRoot.lastPathComponent,
            availability: .available
        )
        let observation = try sourceObservationRuntimeObservation(
            id: UUID(),
            sourceID: source.id,
            fileURL: observedISO
        )
        let catalogURL = libraryRoot.appendingPathComponent("catalog.sqlite3")
        let store = CatalogStore(catalogURL: catalogURL)
        try await store.upsertLibrarySource(source)
        let scanAt = Date()
        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            expectedSourceRevision: source.revision,
            startedAt: scanAt,
            completedAt: scanAt,
            outcome: .completed,
            availability: .available,
            images: [observation],
            visitedEntryCount: 1
        ))
        let persistedSource = try #require(
            try await store.listLibrarySources().first { $0.id == source.id }
        )
        let persistedObservation = try #require(
            try await store.listDiscoveredLibraryImages(sourceID: source.id)
                .first { $0.id == observation.id }
        )
        return Fixture(
            parentRoot: parentRoot,
            libraryRoot: libraryRoot,
            observedISO: observedISO,
            source: persistedSource,
            observation: persistedObservation
        )
    }

    private func makeVerifyRequest(
        fixture: Fixture
    ) throws -> LibrarySourceObservationReconciliationRequest {
        var request = LibrarySourceObservationReconciliationRequest(
            sourceID: fixture.source.id,
            observationID: fixture.observation.id,
            expectedSourceRevision: fixture.source.revision,
            bookmarkData: try sourceObservationRuntimeBookmark(for: fixture.observedISO),
            intent: .verifyOnly,
            admissionEvidence: nil
        )
        request.sourceLease = try sourceObservationRuntimeLease(
            for: request,
            observationFingerprintSHA256: fixture.observation.observationFingerprintSHA256,
            contentSHA256: nil,
            byteCount: fixture.observation.byteCount
        )
        return request
    }

    @Test("mounted-evidence admission merges a validated Gemma verdict")
    func mountedAdmissionMergesGemmaVerdict() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: StubGemmaClassifier(verdict: verdict())
        )

        let preparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            request: try makeVerifyRequest(fixture: fixture),
            commandID: UUID()
        )
        guard case .verified(let verified) = preparation else {
            Issue.record("The verification preparation was not verified")
            return
        }
        #expect(verified.classification.family == .ubuntu)
        #expect(verified.classification.architecture == .x86_64)
        #expect(verified.classification.kernelArguments == ["autoinstall", "quiet"])
        #expect(verified.classification.recommendation?.contains("ubuntu-casper") == true)
        #expect(verified.classification.observedFirmware == [.uefiX64])
        // The projection survives the full admission seam for the UI.
        let assessment = verified.classification.gemmaAssessment
        #expect(assessment != nil)
        #expect(assessment?.suggestedFamily == .ubuntu)
        #expect(assessment?.bootFramework == .casper)
        #expect(assessment?.confidence == 0.95)
    }

    @Test("an absent or failing Gemma tier leaves the deterministic classification untouched")
    func absentGemmaTierLeavesClassificationUntouched() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: StubGemmaClassifier(verdict: nil)
        )

        let preparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            request: try makeVerifyRequest(fixture: fixture),
            commandID: UUID()
        )
        guard case .verified(let verified) = preparation else {
            Issue.record("The verification preparation was not verified")
            return
        }
        #expect(verified.classification.family == .unknown)
        #expect(verified.classification.kernelArguments == nil)
        #expect(verified.classification.recommendation == nil)
        #expect(verified.classification.observedFirmware == nil)
    }

    @Test("a throwing Gemma tier never fails admission")
    func throwingGemmaTierNeverFailsAdmission() async throws {
        struct ThrowingClassifier: GemmaEvidenceClassifying {
            func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
                throw GemmaClassificationError.invalidModelOutput("boom")
            }
        }
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: ThrowingClassifier()
        )

        let preparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            request: try makeVerifyRequest(fixture: fixture),
            commandID: UUID()
        )
        guard case .verified(let verified) = preparation else {
            Issue.record("The verification preparation was not verified")
            return
        }
        #expect(verified.classification.family == .unknown)
    }

    // MARK: - Enrichment cache

    private final class CountingGemmaClassifier: GemmaEvidenceClassifying, @unchecked Sendable {
        private let lock = NSLock()
        private let identity: String?
        private var classifyCount = 0
        let verdict: GemmaEvidenceVerdict?

        var modelIdentity: String? { identity }
        var calls: Int { lock.withLock { classifyCount } }

        init(identity: String?, verdict: GemmaEvidenceVerdict?) {
            self.identity = identity
            self.verdict = verdict
        }

        func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
            lock.withLock { classifyCount += 1 }
            return verdict
        }
    }

    @Test("the cache round-trips verdicts and evicts oldest beyond capacity")
    func cacheRoundTripAndEviction() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gemma-cache-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let cache = GemmaEnrichmentCache(url: url, capacity: 2)
        let verdict = verdict()
        let key = try #require(
            GemmaEnrichmentCache.key(for: bundle(), modelIdentity: "model-a")
        )
        cache.store(verdict, forKey: key)
        #expect(cache.entry(forKey: key) == verdict)
        // LRU eviction: storing two more keys evicts the first.
        let second = try #require(
            GemmaEnrichmentCache.key(for: bundle(volumeLabel: "SECOND"), modelIdentity: "model-a")
        )
        let third = try #require(
            GemmaEnrichmentCache.key(for: bundle(volumeLabel: "THIRD"), modelIdentity: "model-a")
        )
        cache.store(verdict, forKey: second)
        cache.store(verdict, forKey: third)
        #expect(cache.entry(forKey: key) == nil)
        #expect(cache.entry(forKey: second) == verdict)
        #expect(cache.entry(forKey: third) == verdict)
    }

    @Test("cache keys differ across bundles and model identities")
    func cacheKeyDifferentiation() {
        #expect(
            GemmaEnrichmentCache.key(for: bundle(), modelIdentity: "model-a")
                != GemmaEnrichmentCache.key(for: bundle(volumeLabel: "OTHER"), modelIdentity: "model-a")
        )
        #expect(
            GemmaEnrichmentCache.key(for: bundle(), modelIdentity: "model-a")
                != GemmaEnrichmentCache.key(for: bundle(), modelIdentity: "model-b")
        )
        #expect(GemmaEnrichmentCache.key(for: bundle(), modelIdentity: nil) == nil)
    }

    @Test("a cache hit skips the model on a repeated admission of the same ISO")
    func repeatedAdmissionHitsTheCache() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let classifier = CountingGemmaClassifier(identity: "test-model", verdict: verdict())
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: classifier
        )

        func reconcile() async throws -> ISOClassification {
            let preparation = try await library.prepareLibrarySourceObservationReconciliation(
                fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
                request: try makeVerifyRequest(fixture: fixture),
                commandID: UUID()
            )
            guard case .verified(let verified) = preparation else {
                Issue.record("The verification preparation was not verified")
                return ISOClassification(family: .unknown, displayName: "")
            }
            return verified.classification
        }

        let first = try await reconcile()
        #expect(first.family == .ubuntu)
        #expect(classifier.calls == 1)
        let second = try await reconcile()
        #expect(second.family == .ubuntu)
        #expect(second == first)
        #expect(classifier.calls == 1, "the second admission must reuse the cached verdict")
    }

    // MARK: - Tokenizer conformance vectors (landed payload)

    private struct TokenizerVectorFile: Decodable {
        struct EncodeVector: Decodable {
            let text: String
            let ids: [Int]
        }

        struct DecodeVector: Decodable {
            let ids: [Int]
            let text: String
        }

        let schemaVersion: Int
        let encode: [EncodeVector]
        let decode: [DecodeVector]
    }

    /// The conversion lane's emitted vectors live under the repo payload
    /// (git-ignored). The test is enabled only where the payload exists so
    /// the suite stays green on machines without the model.
    private static let conformancePayloadRoot: URL? = {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let root = repoRoot.appendingPathComponent(
            "Resources/App/ThirdParty/gemma-classifier",
            isDirectory: true
        )
        let marker = root.appendingPathComponent("gemma-vocab.json")
        return FileManager.default.fileExists(atPath: marker.path) ? root : nil
    }()

    @Test("tokenizer conformance vectors from the landed payload",
          .enabled(if: Self.conformancePayloadRoot != nil))
    func tokenizerConformanceVectors() throws {
        let root = try #require(Self.conformancePayloadRoot)
        let tokenizer = try GemmaTokenizer(
            contentsOf: root.appendingPathComponent("gemma-vocab.json")
        )
        let vectors = try JSONDecoder().decode(
            TokenizerVectorFile.self,
            from: Data(contentsOf: root.appendingPathComponent("tokenizer-test-vectors.json"))
        )
        #expect(vectors.schemaVersion == 1)
        for vector in vectors.encode {
            #expect(
                tokenizer.encode(vector.text) == vector.ids,
                "encode mismatch for \(String(reflecting: vector.text))"
            )
        }
        for vector in vectors.decode {
            #expect(
                tokenizer.decode(vector.ids) == vector.text,
                "decode mismatch for \(vector.ids)"
            )
        }
    }
}

private func sourceObservationRuntimeBookmark(for url: URL) throws -> Data {
    try url.bookmarkData(
        options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
        includingResourceValuesForKeys: nil,
        relativeTo: nil
    )
}

private func sourceObservationRuntimeLease(
    for request: LibrarySourceObservationReconciliationRequest,
    observationFingerprintSHA256: String,
    contentSHA256: String?,
    byteCount: Int64
) throws -> LibrarySourceLease {
    let issuedAt = Date().addingTimeInterval(-1)
    return LibrarySourceLease(
        sessionID: UUID(),
        sourceID: request.sourceID,
        sourceRevision: request.expectedSourceRevision,
        observationID: request.observationID,
        generation: 1,
        bookmarkSHA256: request.bookmarkSHA256,
        observationFingerprintSHA256: observationFingerprintSHA256,
        contentSHA256: contentSHA256,
        verifiedByteCount: byteCount,
        issuedAt: issuedAt,
        expiresAt: issuedAt.addingTimeInterval(120)
    )
}

private func sourceObservationRuntimeObservation(
    id: UUID,
    sourceID: UUID,
    fileURL: URL
) throws -> DiscoveredLibraryImage {
    let values = try fileURL.resourceValues(forKeys: [
        .fileSizeKey,
        .contentModificationDateKey,
        .fileResourceIdentifierKey,
        .volumeIdentifierKey,
    ])
    return DiscoveredLibraryImage(
        id: id,
        sourceID: sourceID,
        relativePath: fileURL.lastPathComponent,
        filename: fileURL.lastPathComponent,
        byteCount: Int64(try #require(values.fileSize)),
        modificationDate: try #require(values.contentModificationDate),
        fileResourceIdentifier: sourceObservationRuntimeArchive(values.fileResourceIdentifier),
        volumeIdentifier: sourceObservationRuntimeArchive(values.volumeIdentifier),
        discoveredAt: Date()
    )
}

private func sourceObservationRuntimeArchive(
    _ identifier: (any NSCopying & NSSecureCoding & NSObjectProtocol)?
) -> Data? {
    guard let identifier else { return nil }
    return try? NSKeyedArchiver.archivedData(
        withRootObject: identifier,
        requiringSecureCoding: true
    )
}
