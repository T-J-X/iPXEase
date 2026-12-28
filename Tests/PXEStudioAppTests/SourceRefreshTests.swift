import Foundation
import PXECore
import PXEServiceKit
import Testing
@testable import PXEStudioApp

@Suite("Library source refresh", .serialized)
@MainActor
struct SourceRefreshTests {
    @Test("library source controls use one immutable lowercase UUID grammar")
    func librarySourceControlIdentifiersAreCanonical() throws {
        let id = try #require(UUID(uuidString: "ABCDEFAB-1234-5678-9ABC-DEF012345678"))
        let canonicalID = "abcdefab-1234-5678-9abc-def012345678"

        #expect(StudioControlID.LibrarySources.row(id: id) == "librarySource.\(canonicalID)")
        for operation in [
            "patterns", "includePatterns", "excludePatterns", "savePatterns",
            "enabled", "recursive", "askEveryTime", "moveEarlier", "moveLater",
            "authorizeAndScan", "scan", "chooseFolder", "release", "pruneCache", "remove",
        ] {
            #expect(
                StudioControlID.LibrarySources.control(operation, id: id)
                    == "librarySource.\(canonicalID).\(operation)"
            )
        }
    }

    @Test("descriptor retry classification excludes logical helper failures")
    func descriptorRetryClassification() {
        let busy = ServiceErrorDTO(
            code: "busy",
            message: "The helper is busy.",
            retryAfterMilliseconds: 250
        )
        let unauthorized = ServiceErrorDTO(
            code: "authorizationRequired",
            message: "Authorization is required."
        )
        let definitiveDeadline = ServiceErrorDTO(
            code: "deadlineExceeded",
            message: "The daemon rejected the operation before commit."
        )
        let interrupted = NSError(
            domain: NSCocoaErrorDomain,
            code: CocoaError.Code.xpcConnectionInterrupted.rawValue
        )

        #expect(!ProductionStudioService.isIndeterminateDescriptorOutcome(busy))
        #expect(!ProductionStudioService.isIndeterminateDescriptorOutcome(unauthorized))
        #expect(!ProductionStudioService.isIndeterminateDescriptorOutcome(definitiveDeadline))
        #expect(ProductionStudioService.isIndeterminateDescriptorOutcome(interrupted))
        #expect(ProductionStudioService.isIndeterminateDescriptorOutcome(
            DaemonXPCContractError.deadlineExceeded
        ))
        #expect(!StudioStatusReadOrder.isRetryableXPCTransportError(busy))
        #expect(!StudioStatusReadOrder.isRetryableXPCTransportError(unauthorized))
    }

    @Test("passive helper-enabled failures retain the last listing without interrupting the user")
    func passiveEnabledHelperFailureIsNonmodal() async {
        let source = makeSource()
        let service = StudioServiceStub()
        service.librarySourceListingResults = [
            .success(StudioLibrarySourceListing(sources: [source], discoveredImages: [])),
            .failure(StudioServiceError.helperUnavailable),
        ]
        let model = StudioAppModel(service: service)
        model.helperStatus = .enabled

        await model.refreshLibrarySources()
        await model.refreshLibrarySources()

        #expect(model.librarySources.map(\.id) == [source.id])
        #expect(model.librarySourcesAreStale)
        #expect(model.librarySourceFailure?.phase == .listing)
        #expect(model.librarySourceFailure?.isRetryable == true)
        #expect(model.presentedError == nil)
    }

    @Test("passive helper-disabled failures retain actionable approval recovery")
    func passiveDisabledHelperFailureExplainsRecovery() async {
        let service = StudioServiceStub()
        service.librarySourceListingResults = [.failure(StudioServiceError.helperUnavailable)]
        let model = StudioAppModel(service: service)
        model.helperStatus = .notRegistered

        await model.refreshLibrarySources()

        #expect(model.librarySourcesAreStale)
        #expect(model.librarySourceFailure?.recoverySuggestion.contains("approve") == true)
        #expect(model.presentedError == nil)
    }

    @Test("an explicit source refresh presents its failure")
    func explicitRefreshPresentsFailure() async {
        let service = StudioServiceStub()
        service.librarySourceListingResults = [.failure(StudioServiceError.helperUnavailable)]
        let model = StudioAppModel(service: service)
        model.helperStatus = .enabled

        await model.refreshLibrarySources(presentsError: true)

        #expect(model.librarySourcesAreStale)
        #expect(model.librarySourceFailure?.phase == .listing)
        #expect(model.presentedError?.contains("load library sources") == true)
    }

    @Test(
        "source scan failures retain source identity and specific recovery",
        arguments: [
            (LibrarySourceAvailability.staleBookmark, "Repair"),
            (LibrarySourceAvailability.permissionDenied, "read access"),
            (LibrarySourceAvailability.volumeMissing, "Reconnect"),
        ]
    )
    func scanFailureRecovery(availability: LibrarySourceAvailability, expectedRecovery: String) {
        let sourceID = UUID()
        let model = StudioAppModel(service: StudioServiceStub())
        model.recordLibrarySourceScanFailure(
            LibrarySourceScanResult(
                sourceID: sourceID,
                startedAt: .now,
                outcome: .failed,
                availability: availability,
                bookmarkWasStale: availability == .staleBookmark,
                errorCode: availability.rawValue,
                errorMessage: "Source scan failed"
            )
        )

        #expect(model.librarySourceFailure?.sourceID == sourceID)
        #expect(model.librarySourceFailure?.phase == .scanning)
        #expect(model.librarySourceFailure?.recoverySuggestion.contains(expectedRecovery) == true)
        #expect(model.librarySourcesAreStale)
        #expect(model.presentedError?.contains("Source scan failed") == true)
    }

    enum SourceChange: CaseIterable, Sendable { case renamed, reconnected, replaced, removed }

    @Test("a changed folder grant needs fresh confirmation before removal or release",
          arguments: SourceChange.allCases, [false, true])
    func staleFolderConfirmation(_ change: SourceChange, release: Bool) async {
        let reviewed = makeSource()
        var current = reviewed
        switch change {
        case .renamed:
            current.name = "Renamed"
            current.revision += 1
        case .reconnected, .replaced:
            current.bookmarkData = Data("replacement".utf8)
            current.bookmarkSHA256 = LibrarySource.digest(current.bookmarkData)
            current.folderDisplayHint = "Other folder"
            if change == .reconnected { current.revision += 1 }
        case .removed:
            break
        }
        let service = StudioServiceStub()
        let model = authorizedModel(service: service)
        model.librarySources = change == .removed ? [] : [current]
        if release { model.releaseLibrarySource(reviewed) }
        else { model.removeLibrarySource(reviewed) }
        await waitUntil { !model.isLibrarySourceDomainBusy }
        #expect(service.removedLibrarySources.isEmpty)
        #expect(service.upsertedLibrarySources.isEmpty)
        #expect(model.presentedError?.contains("Review") == true)
    }

    @Test("a replacement folder grant cannot inherit a queued confirmation", arguments: [false, true])
    func grantReplacedBeforeDispatch(release: Bool) async {
        let reviewed = makeSource()
        var replacement = reviewed
        replacement.bookmarkData = Data("replacement".utf8)
        replacement.bookmarkSHA256 = LibrarySource.digest(replacement.bookmarkData)
        let service = StudioServiceStub()
        let model = authorizedModel(service: service)
        model.librarySources = [reviewed]
        if release { model.releaseLibrarySource(reviewed) }
        else { model.removeLibrarySource(reviewed) }
        // Same MainActor turn. The requested operation has not yet reached the service.
        model.librarySources = [replacement]
        await waitUntil { !model.isLibrarySourceDomainBusy }
        #expect(service.removedLibrarySources.isEmpty)
        #expect(service.upsertedLibrarySources.isEmpty)
        #expect(model.librarySources == [replacement])
        #expect(model.presentedError?.contains("Review") == true)
    }

    @Test("folder removal only submits the reviewed grant, independent of other rows")
    func confirmedFolderRemoval() async {
        let reviewed = makeSource()
        var other = makeSource()
        other.bookmarkData = Data("other".utf8)
        other.bookmarkSHA256 = LibrarySource.digest(other.bookmarkData)
        other.folderDisplayHint = "Other"
        let service = StudioServiceStub()
        service.librarySourceRemovalResults = [.success(.init(sources: [other], discoveredImages: []))]
        let model = authorizedModel(service: service)
        model.librarySources = [other, reviewed]
        model.removeLibrarySource(reviewed)
        await waitUntil { !model.isLibrarySourceDomainBusy }
        #expect(service.removedLibrarySources.count == 1)
        #expect(service.removedLibrarySources.first?.id == reviewed.id)
        #expect(service.removedLibrarySources.first?.revision == reviewed.revision)
        #expect(model.librarySources.map(\.id) == [other.id])
    }

    @Test("release and Ask Every Time controls persist truthful source state")
    func sourceAccessControlsPersistTruthfulState() async throws {
        let source = makeSource()
        let service = StudioServiceStub()
        service.librarySourceUpsertHandler = { incoming in
            var persisted = incoming
            persisted.revision += 1
            return StudioLibrarySourceListing(sources: [persisted], discoveredImages: [])
        }
        let model = authorizedModel(service: service)
        model.librarySources = [source]

        model.setLibrarySourceAccessPolicy(source.id, policy: .askEveryTime)
        await waitUntil {
            service.upsertedLibrarySources.count == 1 && !model.isLibrarySourceDomainBusy
        }
        let asked = try #require(service.upsertedLibrarySources.first)
        #expect(asked.accessPolicy == .askEveryTime)
        #expect(!asked.isAccessReleased)
        #expect(model.librarySources.first?.accessPolicy == .askEveryTime)

        let updated = try #require(model.librarySources.first)
        model.releaseLibrarySource(updated)
        await waitUntil {
            service.upsertedLibrarySources.count == 2 && !model.isLibrarySourceDomainBusy
        }
        let released = try #require(service.upsertedLibrarySources.last)
        #expect(released.isAccessReleased)
        #expect(!released.isEnabled)
        #expect(released.availability == .permissionDenied)
        #expect(released.errorCode == "accessReleased")
        #expect(model.librarySources.first?.isAccessReleased == true)
    }

    @Test("derived-cache prune presents a bounded helper result")
    func derivedCachePrunePresentsBoundedResult() async throws {
        let source = makeSource()
        let service = StudioServiceStub()
        service.librarySourceCachePruneResults = [.success(.init(
            commandID: UUID(),
            sourceID: source.id,
            expectedSourceRevision: source.revision,
            prunedFileCount: 2,
            prunedByteCount: 42,
            cacheWasPresent: true
        ))]
        let model = authorizedModel(service: service)
        model.librarySources = [source]

        model.pruneLibrarySourceDerivedCache(source.id)
        await waitUntil {
            service.prunedLibrarySourceCaches.count == 1 && model.librarySourceCacheNotice != nil
        }

        #expect(service.prunedLibrarySourceCaches.first?.id == source.id)
        #expect(model.librarySourceCacheNotice == "Pruned 2 derived-cache files (42 bytes).")
        #expect(model.presentedError == nil)
    }

    @Test("replacing a disabled source preserves its enabled state")
    func replacementPreservesEnabledState() async throws {
        var prior = makeSource()
        prior.isEnabled = false
        let service = StudioServiceStub()
        service.librarySourceUpsertResults = [
            .success(.init(sources: [prior], discoveredImages: [])),
        ]
        let model = authorizedModel(service: service)
        model.librarySources = [prior]
        let folder = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        model.upsertLibrarySource(from: folder, replacing: prior.id)
        await waitUntil { service.upsertedLibrarySources.count == 1 && !model.isScanningLibrarySource }

        #expect(service.upsertedLibrarySources.first?.id == prior.id)
        #expect(service.upsertedLibrarySources.first?.isEnabled == false)
        #expect(service.committedLibrarySourceScans.isEmpty)
    }

    @Test("reselecting an existing folder reuses its source identity")
    func reselectingExistingFolderDoesNotCreateDuplicateBookmark() async throws {
        let folder = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let bookmark = try folder.bookmarkData(
            options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
            includingResourceValuesForKeys: [.volumeIdentifierKey],
            relativeTo: nil
        )
        var prior = StudioLibrarySource(
            name: folder.lastPathComponent,
            isEnabled: false,
            bookmarkData: bookmark,
            bookmarkSHA256: LibrarySource.digest(bookmark),
            folderDisplayHint: folder.lastPathComponent
        )
        prior.revision = 4
        let service = StudioServiceStub()
        service.librarySourceUpsertResults = [
            .success(.init(sources: [prior], discoveredImages: [])),
        ]
        let model = authorizedModel(service: service)
        model.librarySources = [prior]

        model.upsertLibrarySource(from: folder)
        await waitUntil { service.upsertedLibrarySources.count == 1 && !model.isLibrarySourceDomainBusy }

        let submitted = try #require(service.upsertedLibrarySources.first)
        #expect(submitted.id == prior.id)
        #expect(submitted.revision == prior.revision)
        #expect(submitted.bookmarkSHA256 == prior.bookmarkSHA256)
        #expect(model.presentedError == nil)
    }

    @Test("a persisted folder bookmark reopens for a real read-only scan without mutating the source")
    func persistedFolderBookmarkReopensForRealScan() async throws {
        let folder = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let iso = folder.appendingPathComponent("Ubuntu.iso")
        let originalBytes = Data("reference-in-place-iso".utf8)
        try originalBytes.write(to: iso)
        let bookmark = try folder.bookmarkData(
            options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
            includingResourceValuesForKeys: [.volumeIdentifierKey],
            relativeTo: nil
        )
        var prior = StudioLibrarySource(
            id: UUID(),
            name: folder.lastPathComponent,
            isEnabled: true,
            bookmarkData: bookmark,
            bookmarkSHA256: LibrarySource.digest(bookmark),
            folderDisplayHint: folder.lastPathComponent
        )
        prior.accessPolicy = .persistedBookmark

        let service = StudioServiceStub()
        service.librarySourceUpsertResults = [
            .success(.init(sources: [prior], discoveredImages: [])),
        ]
        let model = authorizedModel(service: service)
        model.librarySources = [prior]

        model.upsertLibrarySource(from: folder, replacing: prior.id)
        await waitUntil {
            service.upsertedLibrarySources.count == 1 && !model.isLibrarySourceDomainBusy
        }
        #expect(service.committedLibrarySourceScans.isEmpty)
        #expect(!model.supportsFolderObservation)
        let saved = try #require(model.librarySources.first)
        let pages = SourceRefreshPageCollector()
        let summary = try await LibrarySourcePagedScanner().scan(saved.asCore(),
            onBegin: { _, _ in }, onPage: { await pages.append($0) })
        #expect(summary.progress.discoveredImages == 1)
        #expect(await pages.imageCount == 1)
        #expect(model.librarySourceFailure == nil)
        #expect(try Data(contentsOf: iso) == originalBytes)
    }

    @Test("source pattern editor normalizes bounded include and exclude lists")
    func sourcePatternPresentationIsBoundedAndDeterministic() {
        let parsed = StudioLibrarySourcePatternPresentation.parse(
            includeText: "*.iso, *.img\n*.iso",
            excludeText: "Windows*\n\nWindows*"
        )

        #expect(parsed?.include == ["*.iso", "*.img"])
        #expect(parsed?.exclude == ["Windows*"])
        #expect(StudioLibrarySourcePatternPresentation.parse(
            includeText: "",
            excludeText: "*.tmp"
        ) == nil)
        #expect(StudioLibrarySourcePatternPresentation.validationError(
            includeText: "subfolder/*.iso",
            excludeText: ""
        )?.contains("filename literals") == true)
    }

    @Test("saving source patterns uses the existing revision-bound source upsert")
    func savingSourcePatternsUsesExistingUpsertBoundary() async throws {
        let source = makeSource()
        var returned = source
        returned.includePatterns = ["*.iso", "*.img"]
        returned.excludePatterns = ["Windows*"]
        returned.revision = source.revision + 1
        let service = StudioServiceStub()
        service.librarySourceUpsertResults = [
            .success(.init(sources: [returned], discoveredImages: [])),
        ]
        let model = authorizedModel(service: service)
        model.librarySources = [source]

        model.setLibrarySourcePatterns(
            source.id,
            includePatterns: returned.includePatterns,
            excludePatterns: returned.excludePatterns
        )
        await waitUntil {
            service.upsertedLibrarySources.count == 1 && !model.isLibrarySourceDomainBusy
        }

        let submitted = try #require(service.upsertedLibrarySources.first)
        #expect(submitted.includePatterns == returned.includePatterns)
        #expect(submitted.excludePatterns == returned.excludePatterns)
        #expect(model.librarySources.first?.revision == returned.revision)
        #expect(model.presentedError == nil)
    }

    @Test("moving a source submits one revision-bound position and applies the authoritative order")
    func movingSourceUsesExistingUpsertBoundary() async throws {
        func source(_ name: String, order: Int64) -> StudioLibrarySource {
            let bookmark = Data("bookmark-\(name)".utf8)
            return StudioLibrarySource(
                name: name,
                isEnabled: true,
                bookmarkData: bookmark,
                bookmarkSHA256: LibrarySource.digest(bookmark),
                folderDisplayHint: name,
                sortOrder: order
            )
        }

        let first = source("First", order: 0)
        let second = source("Second", order: 1)
        let third = source("Third", order: 2)
        var returnedSecond = second
        returnedSecond.sortOrder = 0
        returnedSecond.revision = 2
        var returnedFirst = first
        returnedFirst.sortOrder = 1
        returnedFirst.revision = 2
        let authoritative = [returnedSecond, returnedFirst, third]

        let service = StudioServiceStub()
        service.librarySourceUpsertResults = [
            .success(.init(sources: authoritative, discoveredImages: [])),
        ]
        let model = authorizedModel(service: service)
        model.librarySources = [first, second, third]

        model.moveLibrarySource(first.id, by: -1)
        model.moveLibrarySource(third.id, by: 1)
        model.moveLibrarySource(second.id, by: .min)
        #expect(service.upsertedLibrarySources.isEmpty)

        model.moveLibrarySource(second.id, by: -1)
        await waitUntil {
            service.upsertedLibrarySources.count == 1 && !model.isLibrarySourceDomainBusy
        }

        let submitted = try #require(service.upsertedLibrarySources.first)
        #expect(submitted.id == second.id)
        #expect(submitted.sortOrder == 0)
        #expect(submitted.revision == second.revision)
        #expect(model.librarySources == authoritative)
        #expect(model.presentedError == nil)
    }

    @Test("a source-filtered scan response preserves other folders and a stale full listing")
    func scanResponseMergesAuthoritativeSourceSlice() async {
        var first = makeSource()
        first.sortOrder = 0
        let secondBookmark = Data("second-bookmark".utf8)
        let second = StudioLibrarySource(
            name: "Second folder",
            isEnabled: true,
            bookmarkData: secondBookmark,
            bookmarkSHA256: LibrarySource.digest(secondBookmark),
            folderDisplayHint: "Second folder",
            sortOrder: 1
        )
        let observedAt = Date(timeIntervalSince1970: 1_786_000_000)
        let oldFirstObservation = makeObservation(
            source: first,
            filename: "old.iso",
            observedAt: observedAt
        )
        let secondObservation = makeObservation(
            source: second,
            filename: "second.iso",
            observedAt: observedAt
        )
        var refreshedFirst = first
        refreshedFirst.revision = 2
        let newFirstObservation = makeObservation(
            source: refreshedFirst,
            filename: "new.iso",
            observedAt: observedAt.addingTimeInterval(1)
        )
        let service = StudioServiceStub()
        service.librarySourceListingResults = [
            .success(.init(
                sources: [first, second],
                discoveredImages: [oldFirstObservation, secondObservation]
            )),
            .failure(StudioServiceError.helperUnavailable),
        ]
        let model = StudioAppModel(service: service)
        model.helperStatus = .enabled
        await model.refreshLibrarySources()
        await model.refreshLibrarySources()
        let listingFailure = model.librarySourceFailure
        #expect(model.librarySourcesAreStale)

        model.applyLibrarySourceScanListing(
            .init(sources: [refreshedFirst], discoveredImages: [newFirstObservation]),
            sourceID: first.id
        )

        #expect(model.librarySources.map(\.id) == [first.id, second.id])
        #expect(model.librarySources.first?.revision == 2)
        #expect(model.discoveredLibraryImages.map(\.id).contains(secondObservation.id))
        #expect(!model.discoveredLibraryImages.map(\.id).contains(oldFirstObservation.id))
        #expect(model.discoveredLibraryImages.map(\.id).contains(newFirstObservation.id))
        #expect(model.librarySourcesAreStale)
        #expect(model.librarySourceFailure == listingFailure)
    }

    @Test("a source-filtered scan response preserves another folder's failure")
    func scanResponsePreservesDifferentSourceFailure() {
        let first = makeSource()
        var second = makeSource()
        second.name = "Second folder"
        let model = StudioAppModel(service: StudioServiceStub())
        model.librarySources = [first, second]
        model.recordLibrarySourceScanFailure(LibrarySourceScanResult(
            sourceID: second.id,
            startedAt: .now,
            outcome: .failed,
            availability: .volumeMissing,
            errorCode: "volumeMissing",
            errorMessage: "Second folder is offline"
        ))
        let secondFailure = model.librarySourceFailure

        var refreshedFirst = first
        refreshedFirst.revision += 1
        model.applyLibrarySourceScanListing(
            .init(sources: [refreshedFirst], discoveredImages: []),
            sourceID: first.id
        )

        #expect(model.librarySources.first?.revision == refreshedFirst.revision)
        #expect(model.librarySourcesAreStale)
        #expect(model.librarySourceFailure == secondFailure)
    }

    @Test("missing files disappear from the folder working list after a scan")
    func missingDiscoveredFilesAreHiddenFromWorkingList() {
        let source = makeSource()
        let observedAt = Date(timeIntervalSince1970: 1_786_000_000)
        let available = makeObservation(source: source, filename: "kept.iso", observedAt: observedAt)
        var missing = makeObservation(source: source, filename: "removed.iso", observedAt: observedAt)
        missing.availability = .missing
        missing.missingSince = observedAt.addingTimeInterval(1)

        let model = StudioAppModel(service: StudioServiceStub())
        model.discoveredLibraryImages = [missing, available]

        #expect(model.discoveredLibraryImages.count == 2)
        #expect(model.visibleDiscoveredLibraryImages.map(\.filename) == ["kept.iso"])
    }

    @Test("replacement keeps the committed revision without reviving an unavailable legacy scanner")
    func enabledReplacementKeepsCommittedRevision() async throws {
        var prior = makeSource()
        prior.revision = 4
        let service = StudioServiceStub()
        service.librarySourceUpsertHandler = { submitted in
            var persisted = submitted
            persisted.revision = submitted.revision + 1
            return .init(sources: [persisted], discoveredImages: [])
        }
        let model = authorizedModel(service: service)
        model.librarySources = [prior]
        let folder = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        model.upsertLibrarySource(from: folder, replacing: prior.id)
        await waitUntil {
            service.upsertedLibrarySources.count == 1 && !model.isScanningLibrarySource
        }
        #expect(service.upsertedLibrarySources.first?.id == prior.id)
        #expect(service.upsertedLibrarySources.first?.revision == 4)
        #expect(model.librarySources.first?.revision == 5)
        #expect(service.committedLibrarySourceScans.isEmpty)
        #expect(!model.supportsFolderObservation)
    }

    @Test("verifying a discovered ISO refreshes its canonical identity without importing it")
    func reconciliationRefreshesIdentity() async {
        var source = makeSource()
        source.revision = 4
        let observedAt = Date(timeIntervalSince1970: 1_786_000_000)
        let coreObservation = DiscoveredLibraryImage(
            id: UUID(),
            sourceID: source.id,
            relativePath: "linux/install.iso",
            filename: "install.iso",
            byteCount: 4_096,
            modificationDate: observedAt,
            discoveredAt: observedAt,
            lastSeenAt: observedAt
        )
        let observation = StudioDiscoveredLibraryImage(
            core: coreObservation,
            sourceName: source.name
        )
        let canonicalImageID = UUID()
        let locationID = UUID()
        let verifiedAt = observedAt.addingTimeInterval(10)
        let identity = LibrarySourceObservationIdentity(
            state: .attached,
            observationFingerprintSHA256: coreObservation.observationFingerprintSHA256,
            contentSHA256: String(repeating: "a", count: 64),
            verifiedByteCount: coreObservation.byteCount,
            verifiedAt: verifiedAt,
            canonicalImageID: canonicalImageID,
            imageLocationID: locationID
        )
        var refreshedCore = coreObservation
        refreshedCore.identity = identity
        var refreshedSource = source
        refreshedSource.revision = 5

        let service = StudioServiceStub()
        service.librarySourceReconciliationResults = [.success(.init(
            commandID: UUID(),
            sourceID: source.id,
            observationID: observation.id,
            sourceRevision: refreshedSource.revision,
            observationFingerprintSHA256: identity.observationFingerprintSHA256,
            contentSHA256: identity.contentSHA256,
            verifiedByteCount: identity.verifiedByteCount,
            verifiedAt: verifiedAt,
            disposition: .attached,
            canonicalImageID: canonicalImageID,
            imageLocationID: locationID,
            catalogRevision: 2
        ))]
        service.librarySourceListingResults = [.success(.init(
            sources: [refreshedSource],
            discoveredImages: [StudioDiscoveredLibraryImage(
                core: refreshedCore,
                sourceName: refreshedSource.name
            )]
        ))]
        let model = authorizedModel(service: service)
        model.librarySources = [source]
        model.discoveredLibraryImages = [observation]

        model.reconcileLibrarySourceObservation(observation.id)
        await waitUntil {
            service.reconciledLibrarySourceObservations.count == 1
                && !model.isScanningLibrarySource
        }

        #expect(service.reconciledLibrarySourceObservations.first?.source.id == source.id)
        #expect(service.reconciledLibrarySourceObservations.first?.observation.id == observation.id)
        #expect(model.discoveredLibraryImages.first?.identity?.state == .attached)
        #expect(model.librarySources.first?.revision == refreshedSource.revision)
    }

    @Test("a committed reconciliation remains successful when its follow-up refresh fails")
    func reconciliationRefreshFailureRetainsAuthoritativeResult() async {
        var source = makeSource()
        source.revision = 8
        let observedAt = Date(timeIntervalSince1970: 1_786_100_000)
        let coreObservation = DiscoveredLibraryImage(
            id: UUID(),
            sourceID: source.id,
            relativePath: "recovery.iso",
            filename: "recovery.iso",
            byteCount: 8_192,
            modificationDate: observedAt,
            discoveredAt: observedAt,
            lastSeenAt: observedAt
        )
        let observation = StudioDiscoveredLibraryImage(
            core: coreObservation,
            sourceName: source.name
        )
        let verifiedAt = observedAt.addingTimeInterval(12)
        let result = LibrarySourceObservationReconciliationResult(
            commandID: UUID(),
            sourceID: source.id,
            observationID: observation.id,
            sourceRevision: source.revision + 1,
            observationFingerprintSHA256: coreObservation.observationFingerprintSHA256,
            contentSHA256: String(repeating: "b", count: 64),
            verifiedByteCount: coreObservation.byteCount,
            verifiedAt: verifiedAt,
            disposition: .verifiedUnmatched,
            catalogRevision: 3
        )
        let service = StudioServiceStub()
        service.librarySourceReconciliationResults = [.success(result)]
        service.librarySourceListingResults = [.failure(StudioServiceError.helperUnavailable)]
        let model = authorizedModel(service: service)
        model.librarySources = [source]
        model.discoveredLibraryImages = [observation]

        model.reconcileLibrarySourceObservation(observation.id)
        await waitUntil {
            service.reconciledLibrarySourceObservations.count == 1
                && !model.isScanningLibrarySource
        }

        #expect(model.discoveredLibraryImages.first?.identity == result.identity)
        #expect(model.librarySources.first?.revision == result.sourceRevision)
        #expect(model.librarySourcesAreStale)
        #expect(model.librarySourceFailure?.phase == .listing)
        #expect(model.librarySourceFailure?.message.contains("identity was verified") == true)
        #expect(model.presentedError == nil)
    }

    @Test("only a verified unmatched ISO is eligible for referenced admission")
    func referenceAdmissionRequiresVerifiedUnmatchedIdentity() {
        let source = makeSource()
        let observedAt = Date(timeIntervalSince1970: 1_786_200_000)
        let unverified = makeObservation(
            source: source,
            filename: "unverified.iso",
            observedAt: observedAt
        )
        var attached = makeVerifiedUnmatchedObservation(
            source: source,
            filename: "attached.iso",
            observedAt: observedAt.addingTimeInterval(1)
        )
        attached.identity?.state = .attached
        attached.identity?.canonicalImageID = UUID()
        attached.identity?.imageLocationID = UUID()
        var stale = makeVerifiedUnmatchedObservation(
            source: source,
            filename: "stale.iso",
            observedAt: observedAt.addingTimeInterval(2)
        )
        stale.identity?.state = .stale

        let service = StudioServiceStub()
        let model = authorizedModel(service: service)
        model.librarySources = [source]
        model.discoveredLibraryImages = [unverified, attached, stale]

        for observation in model.discoveredLibraryImages {
            model.addLibrarySourceObservationAsReference(observation.id)
        }

        #expect(service.admittedLibrarySourceObservations.isEmpty)
        #expect(model.operations.history.isEmpty)
        #expect(!model.isScanningLibrarySource)
    }

    @Test("adding a verified unmatched ISO refreshes both authoritative projections")
    func referenceAdmissionRefreshesSnapshotAndSourceListing() async throws {
        var source = makeSource()
        source.revision = 12
        let observedAt = Date(timeIntervalSince1970: 1_786_300_000)
        let observation = makeVerifiedUnmatchedObservation(
            source: source,
            filename: "ubuntu-server.iso",
            observedAt: observedAt
        )
        let priorIdentity = try #require(observation.identity)
        let canonicalImageID = UUID()
        let imageLocationID = UUID()
        let result = try makeAdmissionResult(
            source: source,
            observation: observation,
            verifiedAt: observedAt.addingTimeInterval(10),
            canonicalImageID: canonicalImageID,
            imageLocationID: imageLocationID
        )
        var refreshedSource = source
        refreshedSource.revision = result.sourceRevision
        var refreshedObservation = observation
        refreshedObservation.identity = result.identity

        let service = StudioServiceStub()
        service.librarySourceReferenceAdmissionResults = [.success(result)]
        service.librarySourceListingResults = [.success(.init(
            sources: [refreshedSource],
            discoveredImages: [refreshedObservation]
        ))]
        let model = authorizedModel(service: service)
        var refreshedSnapshot = model.snapshot
        refreshedSnapshot.revision += 1
        refreshedSnapshot.images = [makeReferencedImage(
            id: canonicalImageID,
            checksum: priorIdentity.contentSHA256 ?? "",
            importedAt: result.verifiedAt
        )]
        service.refreshSnapshotResults = [.success(refreshedSnapshot)]
        model.librarySources = [source]
        model.discoveredLibraryImages = [observation]

        model.addLibrarySourceObservationAsReference(observation.id)
        await waitUntil {
            service.admittedLibrarySourceObservations.count == 1
                && !model.isScanningLibrarySource
        }

        let call = try #require(service.admittedLibrarySourceObservations.first)
        #expect(call.source.id == source.id)
        #expect(call.observation.id == observation.id)
        #expect(call.observation.identity == priorIdentity)
        #expect(service.refreshSnapshotCalls == 1)
        #expect(model.snapshot.images.map(\.id) == [canonicalImageID])
        #expect(model.snapshot.images.first?.family == .custom)
        #expect(model.snapshot.images.first?.readiness == .actionRequired)
        #expect(model.librarySources.first?.revision == result.sourceRevision)
        #expect(model.discoveredLibraryImages.first?.identity == result.identity)
        #expect(model.librarySourceFailure == nil)
        #expect(model.presentedError == nil)
        #expect(model.operations.history.first?.label == "Adding ubuntu-server.iso as a reference…")
        #expect(model.operations.history.first?.outcome == .succeeded)
    }

    @Test("the folder fast add admits an unverified ISO from folder metadata")
    func fastAddAdmitsUnverifiedObservationFromFolderMetadata() async throws {
        let source = makeSource()
        let observedAt = Date(timeIntervalSince1970: 1_786_450_000)
        let observation = makeObservation(
            source: source,
            filename: "fast-add.iso",
            observedAt: observedAt
        )
        #expect(observation.identity == nil)
        let canonicalImageID = UUID()
        let imageLocationID = UUID()
        let verifiedAt = observedAt.addingTimeInterval(10)
        let result = LibrarySourceObservationReconciliationResult(
            commandID: UUID(),
            sourceID: source.id,
            observationID: observation.id,
            sourceRevision: source.revision + 1,
            observationFingerprintSHA256: observation.observationFingerprintSHA256,
            contentSHA256: nil,
            verifiedByteCount: observation.byteCount,
            verifiedAt: verifiedAt,
            disposition: .admittedReferenced,
            canonicalImageID: canonicalImageID,
            imageLocationID: imageLocationID,
            catalogRevision: 1
        )
        var refreshedSource = source
        refreshedSource.revision = result.sourceRevision
        var refreshedObservation = observation
        refreshedObservation.identity = result.identity

        let service = StudioServiceStub()
        service.librarySourceReferenceAdmissionResults = [.success(result)]
        service.librarySourceListingResults = [.success(.init(
            sources: [refreshedSource],
            discoveredImages: [refreshedObservation]
        ))]
        let model = authorizedModel(service: service)
        var refreshedSnapshot = model.snapshot
        refreshedSnapshot.revision += 1
        refreshedSnapshot.images = [makeReferencedImage(
            id: canonicalImageID,
            checksum: "",
            importedAt: verifiedAt
        )]
        service.refreshSnapshotResults = [.success(refreshedSnapshot)]
        model.librarySources = [source]
        model.discoveredLibraryImages = [observation]

        model.fastAddLibrarySourceObservationAsReference(observation.id)
        await waitUntil {
            service.admittedLibrarySourceObservations.count == 1
                && !model.isScanningLibrarySource
        }

        let call = try #require(service.admittedLibrarySourceObservations.first)
        #expect(call.source.id == source.id)
        #expect(call.observation.id == observation.id)
        #expect(call.preferMetadataVerification == true)
        #expect(service.refreshSnapshotCalls == 1)
        #expect(model.snapshot.images.map(\.id) == [canonicalImageID])
        #expect(model.discoveredLibraryImages.first?.identity == result.identity)
        #expect(model.librarySources.first?.revision == result.sourceRevision)
        #expect(model.librarySourceFailure == nil)
        #expect(model.presentedError == nil)
        #expect(model.operations.history.first?.label == "Adding fast-add.iso from folder metadata…")
        #expect(model.operations.history.first?.outcome == .succeeded)
    }

    @Test("the folder fast add requires an observation without an identity")
    func fastAddRequiresUnverifiedObservation() {
        let source = makeSource()
        let observedAt = Date(timeIntervalSince1970: 1_786_460_000)
        let verified = makeVerifiedUnmatchedObservation(
            source: source,
            filename: "already-verified.iso",
            observedAt: observedAt
        )
        let service = StudioServiceStub()
        let model = authorizedModel(service: service)
        model.librarySources = [source]
        model.discoveredLibraryImages = [verified]

        model.fastAddLibrarySourceObservationAsReference(verified.id)

        #expect(service.admittedLibrarySourceObservations.isEmpty)
        #expect(model.operations.history.isEmpty)
        #expect(!model.isScanningLibrarySource)
    }

    @Test("a failed referenced admission retains verified unmatched evidence")
    func referenceAdmissionFailureRetainsVerificationEvidence() async throws {
        let source = makeSource()
        let observedAt = Date(timeIntervalSince1970: 1_786_400_000)
        let observation = makeVerifiedUnmatchedObservation(
            source: source,
            filename: "debian.iso",
            observedAt: observedAt
        )
        let priorIdentity = try #require(observation.identity)
        let service = StudioServiceStub()
        service.librarySourceReferenceAdmissionResults = [
            .failure(StudioServiceError.helperUnavailable),
        ]
        let model = authorizedModel(service: service)
        model.librarySources = [source]
        model.discoveredLibraryImages = [observation]

        model.addLibrarySourceObservationAsReference(observation.id)
        await waitUntil {
            service.admittedLibrarySourceObservations.count == 1
                && !model.isScanningLibrarySource
        }

        #expect(model.discoveredLibraryImages.first?.identity == priorIdentity)
        #expect(model.librarySources.first?.revision == source.revision)
        #expect(service.refreshSnapshotCalls == 0)
        #expect(model.librarySourceFailure?.phase == .addingReference)
        #expect(model.presentedError?.contains("add discovered ISO as a reference") == true)
        #expect(model.operations.history.first?.outcome == .failed(
            StudioServiceError.helperUnavailable.localizedDescription
        ))
    }

    @Test("a committed referenced admission survives both projection refresh failures")
    func referenceAdmissionRefreshFailuresRetainCommittedResult() async throws {
        var source = makeSource()
        source.revision = 20
        let observedAt = Date(timeIntervalSince1970: 1_786_500_000)
        let observation = makeVerifiedUnmatchedObservation(
            source: source,
            filename: "rescue.iso",
            observedAt: observedAt
        )
        let result = try makeAdmissionResult(
            source: source,
            observation: observation,
            verifiedAt: observedAt.addingTimeInterval(15),
            canonicalImageID: UUID(),
            imageLocationID: UUID()
        )
        let service = StudioServiceStub()
        service.librarySourceReferenceAdmissionResults = [.success(result)]
        service.refreshSnapshotResults = [.failure(StudioServiceError.helperUnavailable)]
        service.librarySourceListingResults = [.failure(StudioServiceError.helperUnavailable)]
        let model = authorizedModel(service: service)
        let priorSnapshot = model.snapshot
        model.librarySources = [source]
        model.discoveredLibraryImages = [observation]

        model.addLibrarySourceObservationAsReference(observation.id)
        await waitUntil {
            service.admittedLibrarySourceObservations.count == 1
                && !model.isScanningLibrarySource
        }

        #expect(service.refreshSnapshotCalls == 1)
        #expect(model.snapshot.revision == priorSnapshot.revision)
        #expect(model.discoveredLibraryImages.first?.identity == result.identity)
        #expect(model.librarySources.first?.revision == result.sourceRevision)
        #expect(model.librarySourcesAreStale)
        #expect(model.librarySourceFailure?.phase == .listing)
        #expect(model.librarySourceFailure?.recoverySuggestion.contains("entry is retained") == true)
        #expect(model.presentedError?.contains("Reference was added") == true)
        #expect(model.operations.history.first?.outcome == .succeeded)
    }

    private func makeSource() -> StudioLibrarySource {
        let bookmark = Data("bookmark".utf8)
        return StudioLibrarySource(
            name: "Install Media",
            isEnabled: true,
            bookmarkData: bookmark,
            bookmarkSHA256: LibrarySource.digest(bookmark),
            folderDisplayHint: "Install Media"
        )
    }

    private func makeObservation(
        source: StudioLibrarySource,
        filename: String,
        observedAt: Date
    ) -> StudioDiscoveredLibraryImage {
        StudioDiscoveredLibraryImage(
            core: makeCoreObservation(
                source: source,
                filename: filename,
                observedAt: observedAt
            ),
            sourceName: source.name
        )
    }

    private func makeCoreObservation(
        source: StudioLibrarySource,
        filename: String,
        observedAt: Date
    ) -> DiscoveredLibraryImage {
        DiscoveredLibraryImage(
            id: UUID(),
            sourceID: source.id,
            relativePath: "linux/\(filename)",
            filename: filename,
            byteCount: 4_096,
            modificationDate: observedAt,
            discoveredAt: observedAt,
            lastSeenAt: observedAt
        )
    }

    private func makeVerifiedUnmatchedObservation(
        source: StudioLibrarySource,
        filename: String,
        observedAt: Date
    ) -> StudioDiscoveredLibraryImage {
        let core = makeCoreObservation(
            source: source,
            filename: filename,
            observedAt: observedAt
        )
        var observation = StudioDiscoveredLibraryImage(core: core, sourceName: source.name)
        observation.identity = LibrarySourceObservationIdentity(
            state: .verifiedUnmatched,
            observationFingerprintSHA256: core.observationFingerprintSHA256,
            contentSHA256: String(repeating: "c", count: 64),
            verifiedByteCount: core.byteCount,
            verifiedAt: observedAt.addingTimeInterval(5)
        )
        return observation
    }

    private func makeAdmissionResult(
        source: StudioLibrarySource,
        observation: StudioDiscoveredLibraryImage,
        verifiedAt: Date,
        canonicalImageID: UUID,
        imageLocationID: UUID
    ) throws -> LibrarySourceObservationReconciliationResult {
        let identity = try #require(observation.identity)
        return LibrarySourceObservationReconciliationResult(
            commandID: UUID(),
            sourceID: source.id,
            observationID: observation.id,
            sourceRevision: source.revision + 1,
            observationFingerprintSHA256: identity.observationFingerprintSHA256,
            contentSHA256: identity.contentSHA256,
            verifiedByteCount: identity.verifiedByteCount,
            verifiedAt: verifiedAt,
            disposition: .admittedReferenced,
            canonicalImageID: canonicalImageID,
            imageLocationID: imageLocationID,
            catalogRevision: 1
        )
    }

    private func makeReferencedImage(
        id: UUID,
        checksum: String,
        importedAt: Date
    ) -> StudioBootImage {
        StudioBootImage(
            id: id,
            name: "ubuntu-server.iso",
            release: "Unknown release",
            family: .custom,
            architecture: "unknown",
            sizeBytes: 4_096,
            readiness: .actionRequired,
            secureBoot: false,
            checksum: checksum,
            importedAt: importedAt
        )
    }

    private func authorizedModel(service: StudioServiceStub) -> StudioAppModel {
        var snapshot = StudioSnapshot.empty
        snapshot.connectionState = .available
        snapshot.generatedAt = Date()
        service.initialSnapshot = snapshot
        let model = StudioAppModel(service: service)
        model.helperStatus = .enabled
        model.hasManagementOwner = true
        return model
    }

    private func makeTemporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-source-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        return folder
    }

    private func waitUntil(
        timeout: Duration = .seconds(3),
        condition: @escaping @MainActor () -> Bool
    ) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while !condition() {
            guard clock.now < deadline else {
                Issue.record("Timed out waiting for library-source operation")
                return
            }
            await Task.yield()
        }
    }
}

/// The real bookmark regression follows the new read-only paged traversal;
/// normal app operations still require the coordinator capability.
private actor SourceRefreshPageCollector {
    private(set) var imageCount = 0
    func append(_ page: FolderScanPage) { imageCount += page.images.count }
}
