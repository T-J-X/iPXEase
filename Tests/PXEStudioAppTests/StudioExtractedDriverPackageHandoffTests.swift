import Foundation
import PXECore
import Testing
@testable import PXEServiceKit
@testable import PXEStudioApp

@Suite("Extracted driver package and unsaved profile handoff")
struct StudioExtractedDriverPackageHandoffTests {
    @Test("exact selected flat closure accepts any importer inventory identity and file order")
    func exactClosure() throws {
        let fixture = try Fixture()
        var manifest = fixture.manifest
        manifest.files.reverse()
        try fixture.selection.validateImportedManifest(manifest)
        #expect(manifest.sourceID != fixture.source.id)
        #expect(manifest.files.count == 3)
    }

    enum ManifestChange: CaseIterable, Sendable {
        case changedSYS, changedCatalog, changedINF, changedByteCount, missingPayload, extraFile, duplicateFile, differentINF, renamedPayload
    }

    @Test("signed closure equality rejects changed bytes, sizes, identities or file membership", arguments: ManifestChange.allCases)
    func changedImportedManifest(_ change: ManifestChange) throws {
        let fixture = try Fixture()
        var manifest = fixture.manifest
        switch change {
        case .changedSYS: manifest.files[2].sha256 = String(repeating: "f", count: 64)
        case .changedCatalog: manifest.files[1].sha256 = String(repeating: "f", count: 64)
        case .changedINF: manifest.files[0].sha256 = String(repeating: "f", count: 64)
        case .changedByteCount: manifest.files[2].byteCount += 1
        case .missingPayload: manifest.files.removeLast()
        case .extraFile: manifest.files.append(.init(filename: "unreviewed.sys", byteCount: 1, sha256: String(repeating: "e", count: 64)))
        case .duplicateFile: manifest.files.append(manifest.files[2])
        case .differentINF: manifest.infFilename = "other.inf"
        case .renamedPayload: manifest.files[2].filename = "renamed.sys"
        }
        #expect(throws: WindowsServicingError.sourceChanged) { try fixture.selection.validateImportedManifest(manifest) }
    }

    enum SelectionChange: CaseIterable, Sendable { case absentINF, duplicateSelectedINF, nestedPayload, collidingLeaf }

    @Test("only one exact same-parent signed package can bind a flat imported closure", arguments: SelectionChange.allCases)
    func invalidSelectedClosure(_ change: SelectionChange) throws {
        let fixture = try Fixture()
        var packages = [fixture.package]
        var inf = fixture.package.inf.relativePath
        switch change {
        case .absentINF: inf = "Drivers/VMD/absent.inf"
        case .duplicateSelectedINF: packages.append(fixture.package)
        case .nestedPayload:
            packages = [fixture.makePackage(payloadPath: "Drivers/VMD/nested/fixture.sys")]
        case .collidingLeaf:
            packages = [fixture.makePackage(payloadPath: fixture.package.catalog.relativePath)]
        }
        let selected = StudioExtractedDriverPackageSelection(source: fixture.makeSource(packages: packages),
            infRelativePath: inf, preparedDirectoryURL: fixture.selection.preparedDirectoryURL)
        #expect(throws: WindowsServicingError.sourceChanged) { try selected.validateImportedManifest(fixture.manifest) }
    }

    @Test("a delayed importer cannot substitute SYS bytes while keeping the reviewed INF unchanged")
    func delayedChangedSYS() async throws {
        let fixture = try Fixture()
        let delayed = DelayedManifest()
        let reader = Task {
            let manifest = try await delayed.request()
            try fixture.selection.validateImportedManifest(manifest)
            return manifest
        }
        do {
            try await Self.requireStarted(delayed)
            var changed = fixture.manifest
            changed.files[2].sha256 = String(repeating: "f", count: 64)
            #expect(changed.files[0] == fixture.manifest.files[0])
            await delayed.complete(.success(changed))
            await #expect(throws: WindowsServicingError.sourceChanged) { try await reader.value }
        } catch {
            await delayed.complete(.failure(CancellationError()))
            reader.cancel()
            _ = try? await reader.value
            throw error
        }
        #expect(await delayed.hasPendingRequest == false)
    }

    enum BindingChange: CaseIterable, Sendable { case unchanged, profileRevision, profileImage, sourceImageHash, sourceImageSize, imageFamily, missingProfile, missingImage, draftRevision, draftImage }

    @Test("current saved-profile and image bindings are checked after delayed completion", arguments: BindingChange.allCases)
    func delayedCurrentBindings(_ change: BindingChange) async throws {
        let fixture = try Fixture()
        let handoff = fixture.handoff
        let admitted = try fixture.identity.materialized(at: Fixture.reviewDate)
        var snapshot = fixture.snapshot
        var draft = admitted
        let delayed = DelayedManifest()
        let reader = Task { try await delayed.request() }
        do {
            try await Self.requireStarted(delayed)
            switch change {
            case .unchanged: break
            case .profileRevision: snapshot.profiles[0].revision += 1
            case .profileImage: snapshot.profiles[0].imageID = UUID()
            case .sourceImageHash: snapshot.images[0].checksum = String(repeating: "f", count: 64)
            case .sourceImageSize: snapshot.images[0].sizeBytes += 1
            case .imageFamily: snapshot.images[0].family = .ubuntu
            case .missingProfile: snapshot.profiles.removeAll()
            case .missingImage: snapshot.images.removeAll()
            case .draftRevision: draft.revision += 1
            case .draftImage: draft.imageID = UUID()
            }
            await delayed.complete(.success(fixture.manifest))
            let manifest = try await reader.value
            try fixture.selection.validateImportedManifest(manifest)
            #expect(handoff.matchesCurrentBindings(snapshot: snapshot, draft: draft) == (change == .unchanged))
        } catch {
            await delayed.complete(.failure(CancellationError()))
            reader.cancel()
            _ = try? await reader.value
            throw error
        }
        #expect(await delayed.hasPendingRequest == false)
    }

    enum DraftChange: CaseIterable, Sendable {
        case profile, image, arguments, scriptMode, scriptText, customization, assetPaths, driverSource, passwordRequested
    }

    @Test("captured identity includes every editable input even when materialization normalizes it", arguments: DraftChange.allCases)
    func changedRawIdentity(_ change: DraftChange) throws {
        let fixture = try Fixture()
        let admitted = fixture.identity
        let changed = fixture.makeIdentity(changing: change)
        #expect(changed != admitted)
        #expect(Set([admitted, changed]).count == 2)
    }

    @Test("unchanged new asset path retains its admitted UUID and metadata through later Save")
    func admittedNewAssetSurvivesSave() async throws {
        let fixture = try Fixture()
        let admittedIdentity = fixture.identity
        let admitted = try admittedIdentity.materialized(at: Fixture.reviewDate)
        let admittedCustomization = try #require(admitted.customization)
        let newAsset = try #require(admittedCustomization.assets.last)
        #expect(newAsset.relativePath.rawValue == "boot/new-safe-asset")
        #expect(admittedCustomization.assets.first == fixture.existingAsset)
        #expect(admittedCustomization.assets.count == 2)
        let delayed = DelayedManifest()
        let reader = Task { try await delayed.request() }
        do {
            try await Self.requireStarted(delayed)
            await delayed.complete(.success(fixture.manifest))
            let manifest = try await reader.value
            try fixture.selection.validateImportedManifest(manifest)
            // Compare the actual immutable editing inputs, not a second
            // materialization that may legitimately allocate a new asset UUID.
            #expect(fixture.identity == admittedIdentity)
            var attached = admittedCustomization
            attached.windowsDriverPayload = fixture.deliveryReference
            attached.driverSourceID = fixture.deliveryReference.sourceID
            let forSave = fixture.makeIdentity(customization: attached,
                driverSourceText: fixture.deliveryReference.sourceID.uuidString)
            let saved = try forSave.materialized(at: Fixture.reviewDate.addingTimeInterval(1))
            #expect(saved.customization?.assets == admittedCustomization.assets)
            #expect(saved.customization?.assets.last?.id == newAsset.id)
            #expect(saved.customization?.assets.first == fixture.existingAsset)
            #expect(saved.customization?.windowsDriverPayload == fixture.deliveryReference)
            #expect(!saved.isEnabled)
            #expect(saved.revision == fixture.profile.revision)
        } catch {
            await delayed.complete(.failure(CancellationError()))
            reader.cancel()
            _ = try? await reader.value
            throw error
        }
        #expect(await delayed.hasPendingRequest == false)
    }

    @Test("a path edit during delayed import invalidates the captured raw draft identity")
    func delayedPathChange() async throws {
        let fixture = try Fixture()
        let captured = fixture.identity
        let delayed = DelayedManifest()
        let reader = Task { try await delayed.request() }
        do {
            try await Self.requireStarted(delayed)
            let current = fixture.makeIdentity(changing: .assetPaths)
            await delayed.complete(.success(fixture.manifest))
            let manifest = try await reader.value
            try fixture.selection.validateImportedManifest(manifest)
            #expect(current != captured)
            #expect(fixture.handoff.matchesCurrentBindings(snapshot: fixture.snapshot))
        } catch {
            await delayed.complete(.failure(CancellationError()))
            reader.cancel()
            _ = try? await reader.value
            throw error
        }
        #expect(await delayed.hasPendingRequest == false)
    }

    private static func requireStarted(_ delayed: DelayedManifest) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(2))
        while await !delayed.hasStarted, clock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        guard await delayed.hasStarted else { throw FixtureError.requestDidNotBegin }
    }

    private enum FixtureError: Error { case requestDidNotBegin, duplicateRequest }

    private actor DelayedManifest {
        private var pending: CheckedContinuation<WindowsDriverPayloadManifest, any Error>?
        private(set) var hasStarted = false
        private var completed: Result<WindowsDriverPayloadManifest, any Error>?
        var hasPendingRequest: Bool { pending != nil }

        func request() async throws -> WindowsDriverPayloadManifest {
            guard !hasStarted else { throw FixtureError.duplicateRequest }
            hasStarted = true
            if let completed { return try completed.get() }
            return try await withCheckedThrowingContinuation { pending = $0 }
        }

        func complete(_ result: Result<WindowsDriverPayloadManifest, any Error>) {
            if completed == nil { completed = result }
            let continuation = pending
            pending = nil
            continuation?.resume(with: result)
        }
    }

    private struct Fixture: Sendable {
        static let reviewDate = Date(timeIntervalSince1970: 1_800_000_000)
        let existingAsset: BootAsset
        let image: StudioBootImage
        let profile: BootProfile
        let savedProfile: StudioBootProfile
        let deliveryReference: WindowsDriverDeliveryReference

        init() throws {
            existingAsset = .init(kind: .metadata, relativePath: try ManagedRelativePath("boot/existing"),
                byteCount: 19, sha256: String(repeating: "a", count: 64))
            image = .init(id: UUID(), name: "Synthetic Windows", release: "fixture", family: .windows,
                architecture: "x86_64", sizeBytes: 1_024, readiness: .ready, secureBoot: false,
                supportedFirmware: [.uefiX64], checksum: String(repeating: "b", count: 64), importedAt: Self.reviewDate)
            let customization = BootInstallCustomizationProfile(family: .windows, architecture: .x86_64,
                firmwareIntent: [.uefiX64], assets: [existingAsset])
            profile = .init(name: "Synthetic unsaved profile", imageID: image.id, isEnabled: false,
                allowedFirmware: [.uefiX64], customization: customization, revision: 7,
                createdAt: Self.reviewDate, updatedAt: Self.reviewDate)
            savedProfile = .init(id: profile.id, name: profile.name, subtitle: "Synthetic Windows", imageID: image.id,
                isEnabled: false, isDefault: false, timeoutSeconds: 8, firmware: "UEFI x64",
                allowedFirmware: [.uefiX64], customization: customization, revision: 7,
                createdAt: Self.reviewDate, updatedAt: Self.reviewDate)
            let sourceID = UUID()
            deliveryReference = .init(sourceID: sourceID,
                manifest: .init(kind: .metadata, relativePath: try ManagedRelativePath("DriverPayloads/\(sourceID.uuidString)/manifest.json"),
                    byteCount: 128, sha256: String(repeating: "c", count: 64)))
        }

        var package: WindowsDriverExtractionPackage { makePackage() }

        func makePackage(payloadPath: String = "Drivers/VMD/fixture.sys") -> WindowsDriverExtractionPackage {
            .init(inf: .init(relativePath: "Drivers/VMD/fixture.inf", byteCount: 11, sha256: String(repeating: "1", count: 64)),
                catalog: .init(relativePath: "Drivers/VMD/fixture.cat", byteCount: 13, sha256: String(repeating: "2", count: 64)),
                payload: [.init(relativePath: payloadPath, byteCount: 17, sha256: String(repeating: "3", count: 64))],
                architecture: .x86_64, hardwareIDs: ["PCI\\VEN_8086&DEV_1234"], decoratedOSConstraints: ["NTamd64.10.0"])
        }

        var source: WindowsDriverExtractedSourceReview { makeSource(packages: [package]) }

        func makeSource(packages: [WindowsDriverExtractionPackage]) -> WindowsDriverExtractedSourceReview {
            // These unsigned, inert DTOs exercise client equality only. They do
            // not enroll a worker, authenticate receipts or assert driver trust.
            let jobID = UUID(uuidString: "DA000000-0000-0000-0000-000000000001")!
            let nonce = UUID(uuidString: "DA000000-0000-0000-0000-000000000002")!
            let requestSHA = String(repeating: "d", count: 64)
            let challenge = WindowsServicingWorkerChallenge(jobID: jobID, nonce: nonce, manifestSHA256: requestSHA)
            let request = WindowsDriverArchiveExtractionRequest(schemaVersion: 1, jobID: jobID, nonce: nonce,
                input: .init(relativePath: "source.zip", byteCount: 41, sha256: String(repeating: "a", count: 64)),
                format: .zip, maximumFiles: 2_048, maximumExpandedBytes: 4 * 1_024 * 1_024 * 1_024,
                maximumFileBytes: 512 * 1_024 * 1_024, maximumCompressionRatio: 100, expiresAt: 1_800_003_600)
            let tools = WindowsDriverExtractionTools(cabinetDLLSHA256: String(repeating: "b", count: 64),
                setupAPIDLLSHA256: String(repeating: "c", count: 64))
            let result = WindowsDriverArchiveExtractionResult(challenge: challenge, contextSHA256: String(repeating: "e", count: 64),
                requestSHA256: requestSHA, inputSHA256Before: request.input.sha256, inputSHA256After: request.input.sha256,
                extractionTools: tools, files: packages.flatMap { [$0.inf, $0.catalog] + $0.payload },
                inventory: .init(packages: packages, unresolved: []), requiresReview: true)
            return .init(id: jobID, request: request, result: result, receiptSHA256: String(repeating: "f", count: 64),
                workerPublicKeySHA256: String(repeating: "9", count: 64))
        }

        var selection: StudioExtractedDriverPackageSelection {
            .init(source: source, infRelativePath: package.inf.relativePath,
                preparedDirectoryURL: URL(fileURLWithPath: "/private/tmp/IPXease-inert-prepared-package", isDirectory: true))
        }

        var manifest: WindowsDriverPayloadManifest {
            .init(sourceID: deliveryReference.sourceID, infFilename: "fixture.inf", files: ([package.inf, package.catalog] + package.payload)
                .map { WindowsDriverPayloadFile(filename: ($0.relativePath as NSString).lastPathComponent, byteCount: $0.byteCount, sha256: $0.sha256) })
        }

        var handoff: StudioExtractedDriverPackageHandoff { .init(selection: selection, savedProfile: savedProfile, image: image) }
        var snapshot: StudioSnapshot {
            .init(phase: .offline, serverAddress: "", selectedInterface: "", interfaceLabel: "Synthetic",
                images: [image], profiles: [savedProfile], sessions: [], services: [], throughput: [], activity: [], diagnostics: [],
                libraryBytes: 0, revision: 1)
        }

        var identity: StudioExtractedDriverPackageDraftIdentity { makeIdentity() }

        func makeIdentity(
            changing change: DraftChange? = nil,
            customization suppliedCustomization: BootInstallCustomizationProfile? = nil,
            driverSourceText suppliedDriverSourceText: String? = nil
        ) -> StudioExtractedDriverPackageDraftIdentity {
            var currentProfile = profile
            var currentImage = image
            var arguments = "ip=dhcp"
            var scriptEnabled = false
            var script = ""
            var customization = suppliedCustomization ?? profile.customization!
            var assetPaths = "boot/existing\nboot/new-safe-asset"
            var driverSource = suppliedDriverSourceText ?? ""
            var passwordRequested = false
            switch change {
            case .profile: currentProfile.name = "Changed name"
            case .image: currentImage.checksum = String(repeating: "0", count: 64)
            case .arguments: arguments += "\nquiet"
            case .scriptMode: scriptEnabled = true
            case .scriptText: script = "#!ipxe\nexit"
            case .customization: customization.notes = "Changed draft notes"
            case .assetPaths: assetPaths = "boot/existing\nboot/different-asset"
            case .driverSource: driverSource = UUID().uuidString
            case .passwordRequested: passwordRequested = true
            case nil: break
            }
            return .init(profile: currentProfile, image: currentImage, argumentsText: arguments,
                customScriptDraftEnabled: scriptEnabled, customScriptText: script, customization: customization,
                assetPathsText: assetPaths, driverSourceText: driverSource, windowsPasswordRequested: passwordRequested)
        }
    }
}
