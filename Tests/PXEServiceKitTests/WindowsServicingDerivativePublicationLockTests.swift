import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Prepared publication suspension keeps heartbeat reachable")
struct WindowsServicingDerivativePublicationLockTests {
    @Test("a suspended storage eviction does not retain the publication file lock")
    func heartbeatReadsWhileSelectionAwaitsBudget() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let budget = try BootPayloadStorageBudget(capacityRoot: fixture.root,
            configuredCeilingBytes: 64 * 1_024 * 1_024,
            availableCapacity: { _ in 100 * 1_024 * 1_024 * 1_024 })
        #expect(budget.minimumFreeSpaceReserveBytes == 10 * 1_024 * 1_024 * 1_024)
        let publisher = fixture.publisher(budget: budget)
        // A different reader actor permits the old lock bug to be released
        // after a bounded failure. Blocking the preparing actor itself would
        // prevent its continuation from resuming even when the gate opens.
        let reader = fixture.publisher(budget: budget)
        let catalogue = try await publisher.publishCatalogue(catalog: fixture.catalog,
            profiles: [fixture.profile], serverAddress: "192.0.2.80", httpPort: 8080)
        let store = try BootPublicationStore(libraryRoot: fixture.root)
        let manifest = try store.snapshot(for: catalogue.generationID).manifest
        let route = try #require(manifest.catalogueSnapshot?.entries.first?.selectionPath)
        let gate = EvictionGate()
        try budget.registerEvictor(ownerID: "cache-gate") { _ in
            await gate.wait()
            return true
        }
        budget.upsertCharge(try BootPayloadStorageCharge(ownerID: "cache-gate", chargeID: "synthetic",
            kind: .mediaCache, physicalBytes: 64 * 1_024 * 1_024, lastAccessedAt: .distantPast,
            pinCount: 0, isEvictable: true))
        let selectionTask = Task<Result<PreparedBootSelection, Error>, Never> {
            do {
                return .success(try await publisher.publishPreparedSelection(catalog: fixture.catalog,
                    profile: fixture.profile, catalogueGenerationID: catalogue.generationID,
                    capabilityRoute: "/" + route.rawValue, clientBinding: "020000000038",
                    serverAddress: "192.0.2.80", httpPort: 8080, minimumFreeSpaceReserve: 0))
            } catch { return .failure(error) }
        }
        let observation = HeartbeatObservation()
        var heartbeatTask: Task<Result<BootMenuPublicationSnapshot, Error>, Never>?
        do {
            try #require(await Self.withinDeadline { await gate.hasWaiter },
                "Selection must reach the controlled asynchronous storage eviction.")
            heartbeatTask = Task {
                let result: Result<BootMenuPublicationSnapshot, Error>
                do {
                    result = .success(try await reader.activeMenuPublicationSnapshot(
                        catalog: fixture.catalog, profiles: [fixture.profile], sources: [], discoveries: []))
                } catch { result = .failure(error) }
                await observation.record(result)
                return result
            }
            try #require(await Self.withinDeadline { await observation.completed },
                "Heartbeat must finish while the storage eviction remains suspended.")
            let snapshot = try #require(await observation.snapshot)
            #expect(snapshot.state == .active)
            #expect(snapshot.generationID == catalogue.generationID)
            #expect(snapshot.desiredMatchesActive == true)
            #expect(await gate.hasWaiter)
            await gate.open()
            _ = try await selectionTask.value.get()
            if let heartbeatTask { _ = try await heartbeatTask.value.get() }
            #expect(try store.pointerState().active == catalogue.generationID)
            #expect(try Data(contentsOf: fixture.isoURL) == fixture.isoData)
        } catch {
            // Release the retained continuation before cancellation and joins,
            // including failed prerequisites and the historical flock failure.
            await gate.open()
            selectionTask.cancel()
            heartbeatTask?.cancel()
            _ = await selectionTask.value
            if let heartbeatTask { _ = await heartbeatTask.value }
            throw error
        }
    }

    private static func withinDeadline(_ predicate: @Sendable () async -> Bool) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(3))
        while clock.now < deadline {
            if await predicate() { return true }
            do { try await Task.sleep(for: .milliseconds(2)) } catch { return false }
        }
        return await predicate()
    }

    private actor EvictionGate {
        private var released = false
        private var continuation: CheckedContinuation<Void, Never>?
        var hasWaiter: Bool { continuation != nil }
        func wait() async {
            if released { return }
            await withCheckedContinuation { continuation = $0 }
        }
        func open() {
            released = true
            let retained = continuation
            continuation = nil
            retained?.resume()
        }
    }

    private actor HeartbeatObservation {
        private(set) var completed = false
        private(set) var snapshot: BootMenuPublicationSnapshot?
        func record(_ result: Result<BootMenuPublicationSnapshot, Error>) {
            snapshot = try? result.get()
            completed = true
        }
    }

    /// Tiny test-only media exercises the real publication/budget seam. Its
    /// recipe is not a Windows servicing token or boot qualification claim.
    private struct Fixture: Sendable {
        static let recipeID = "org.pxease.tests.suspended-publication-fixture"
        static let recipes = BootRecipeManifest(recipes: [BootRecipe(id: recipeID,
            displayName: "Suspended publication mechanics fixture", family: .debian,
            architectures: [.x86_64], supportedFirmware: [.uefiX64], secureBootPolicy: .unsupported,
            validatedReleasePatterns: ["13.0"], strategy: .linuxKernel,
            detection: .init(volumeLabelPatterns: ["*debian*"],
                requiredPathPatterns: ["casper/vmlinuz", "casper/initrd"]),
            assets: [.init(role: "kernel", kind: .kernel, candidatePaths: ["casper/vmlinuz"]),
                     .init(role: "initrd", kind: .initrd, candidatePaths: ["casper/initrd"])],
            kernelArguments: ["ip=dhcp", "boot=casper"], readinessTier: .ready,
            installationSourceStrategy: .generationHTTPISO, sourceArgumentName: "url",
            fixtureIDs: ["suspended-publication-mechanics-only"],
            notes: "Synthetic publication mechanics only, no product boot qualification.")])
        let root: URL
        let catalog: ImageCatalog
        let profile: BootProfile
        let isoURL: URL
        let isoData: Data

        init() throws {
            let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
                .appendingPathComponent("IPXeasePublicationLock-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700])
            do {
                let imageID = UUID()
                let isoData = Data("synthetic-iso".utf8)
                let kernel = Data("synthetic-kernel".utf8)
                let initrd = Data("synthetic-initrd".utf8)
                let isoURL = root.appendingPathComponent("Images/\(imageID.uuidString).iso")
                let assetRoot = root.appendingPathComponent("Assets/\(imageID.uuidString)/casper", isDirectory: true)
                try FileManager.default.createDirectory(at: isoURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.createDirectory(at: assetRoot, withIntermediateDirectories: true)
                try isoData.write(to: isoURL, options: .withoutOverwriting)
                try kernel.write(to: assetRoot.appendingPathComponent("vmlinuz"), options: .withoutOverwriting)
                try initrd.write(to: assetRoot.appendingPathComponent("initrd"), options: .withoutOverwriting)
                let image = ManagedBootImage(id: imageID, originalFilename: "synthetic.iso",
                    storedFilename: "\(imageID.uuidString).iso", byteCount: Int64(isoData.count),
                    sha256: WindowsServicingEncoding.sha256(isoData), importedAt: Date(),
                    classification: ISOClassification(family: .debian, displayName: "Synthetic publication",
                        version: "13.0", architecture: .x86_64, supportedFirmware: [.uefiX64],
                        requiredRelativePaths: ["casper/vmlinuz", "casper/initrd"], recipeID: Self.recipeID,
                        kernelArguments: ["ip=dhcp", "boot=casper"]), state: .ready,
                    sourceIntegrityState: .verified, sourceIntegrity: SourceIntegrityRecord(
                        byteCount: Int64(isoData.count), sha256: WindowsServicingEncoding.sha256(isoData)),
                    extractedAssetIntegrityState: .verified, extractedAssetIntegrity: [
                        ExtractedAssetIntegrityRecord(relativePath: "casper/vmlinuz", byteCount: Int64(kernel.count),
                            sha256: WindowsServicingEncoding.sha256(kernel)),
                        ExtractedAssetIntegrityRecord(relativePath: "casper/initrd", byteCount: Int64(initrd.count),
                            sha256: WindowsServicingEncoding.sha256(initrd))])
                self.root = root; self.isoURL = isoURL; self.isoData = isoData
                catalog = ImageCatalog(revision: 1, images: [image])
                profile = BootProfile(id: UUID(), name: "Synthetic publication", imageID: imageID,
                    isEnabled: true, isDefault: true, allowedFirmware: [.uefiX64])
            } catch {
                try? FileManager.default.removeItem(at: root)
                throw error
            }
        }

        func publisher(budget: BootPayloadStorageBudget) -> BootScriptPublisher {
            BootScriptPublisher(libraryRoot: root, faultInjector: { _, _ in },
                availableCapacity: { _ in 100 * 1_024 * 1_024 * 1_024 },
                recipeManifest: Self.recipes, publicationBlockReasonForFamily: { _ in nil },
                bootPayloadStorageBudget: budget)
        }

        func remove() {
            if let store = try? BootPublicationStore(libraryRoot: root),
               let names = try? FileManager.default.contentsOfDirectory(atPath: store.generationsRoot.path) {
                for name in names {
                    if let id = UUID(uuidString: name) {
                        try? store.removeGeneration(at: store.generationURL(for: id))
                    } else {
                        try? store.removeStagingDirectory(at: store.generationsRoot.appendingPathComponent(name))
                    }
                }
            }
            try? FileManager.default.removeItem(at: root)
        }
    }
}
