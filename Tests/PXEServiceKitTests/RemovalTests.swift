import CryptoKit
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Safe image removal")
struct RemovalTests {
    @Test("daemon removal RPC is typed, correlated, idempotent, and returns a fresh snapshot")
    func daemonRemovalRPCContract() async throws {
        let fixture = try await makeRemovalFixture()
        let baseRoot = fixture.root.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: baseRoot) }
        let client = DaemonXPCClientIdentity(processIdentifier: 7_101, effectiveUserIdentifier: 501)
        let policy = ManagementOwnerPolicy(
            store: ManagementPolicyStore(databaseURL: baseRoot.appendingPathComponent("State/management.sqlite3")),
            verifier: RemovalManagementVerifier()
        )
        _ = try await policy.claimInitialOwner(
            operationID: UUID(),
            proof: Data("approved".utf8),
            client: client
        )
        _ = try await BootScriptPublisher(libraryRoot: fixture.root).publish(
            catalog: try await CatalogStore(catalogURL: fixture.root.appendingPathComponent("catalog.sqlite3")).load(),
            serverAddress: "192.0.2.1",
            httpPort: 8080,
            operationID: UUID(),
            minimumFreeSpaceReserve: 0
        )
        let testServiceIdentity = try ServiceIdentity(
            userName: ServiceIdentity.accountName,
            groupName: ServiceIdentity.accountName,
            userID: geteuid(),
            groupID: getegid()
        )
        let identityResolver = FixedServiceIdentityResolver(identity: testServiceIdentity)
        let runtime = DaemonServiceRuntime(
            baseRoot: baseRoot,
            serviceIdentityResolver: identityResolver,
            managementPolicy: policy
        )

        let dependencyRequest = try removalRequest(
            payload: .preflightImageRemoval(ImageRemovalPreflightRequest(
                imageID: fixture.image.id,
                targets: [.catalogRecord]
            ))
        )
        let dependencyEnvelope = await runtime.handle(dependencyRequest, client: client)
        guard case .imageRemovalPrepared(let dependencyResponse) = try dependencyEnvelope.successPayload(for: dependencyRequest) else {
            Issue.record("Expected a typed removal preflight response")
            return
        }
        #expect(!dependencyResponse.preflight.canExecute)
        #expect(dependencyResponse.preflight.blockers.contains { $0.contains("managed ISO") })
        #expect(dependencyResponse.preflight.blockers.contains { $0.contains("extracted assets") })

        let preflightRequest = try removalRequest(
            payload: .preflightImageRemoval(ImageRemovalPreflightRequest(
                imageID: fixture.image.id,
                targets: [.catalogRecord, .managedISOCopy, .extractedAssets]
            ))
        )
        let preflightEnvelope = await runtime.handle(preflightRequest, client: client)
        guard case .imageRemovalPrepared(let preflightResponse) = try preflightEnvelope.successPayload(for: preflightRequest) else {
            Issue.record("Expected a typed removal preflight response")
            return
        }
        let confirmationToken = try #require(preflightResponse.preflight.confirmationToken)
        #expect(preflightResponse.commandID == preflightRequest.commandID)
        #expect(preflightResponse.preflight.canExecute)

        let executeRequest = try removalRequest(
            payload: .removeImage(ImageRemovalExecutionRequest(confirmationToken: confirmationToken))
        )
        let committedEnvelope = await runtime.handle(executeRequest, client: client)
        guard case .imageRemoved(let committed) = try committedEnvelope.successPayload(for: executeRequest) else {
            Issue.record("Expected a typed removal response")
            return
        }
        #expect(committed.commandID == executeRequest.commandID)
        #expect(committed.operationID == executeRequest.commandID)
        // Schema 6 seeds and activates the verified core recipe pack before
        // deletion, so both that projection and the removal advance catalog truth.
        #expect(committed.catalogRevision == 12)
        #expect(committed.auditResult.imageID == fixture.image.id)
        #expect(committed.auditResult.removedTargets.count == 3)
        #expect(!committed.cleanupPending)
        let committedSnapshot = try #require(committed.snapshot)
        #expect(committedSnapshot.images.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: fixture.iso.path))
        #expect(!FileManager.default.fileExists(atPath: fixture.assets.path))
        #expect(FileManager.default.fileExists(atPath: fixture.userSource.path))

        // A lost first reply can be retried with the same command ID after the
        // catalog commit. The daemon must return the cached typed response rather
        // than attempting to consume the confirmation token a second time.
        let retryEnvelope = await runtime.handle(executeRequest, client: client)
        #expect(retryEnvelope == committedEnvelope)
        #expect(try retryEnvelope.successPayload(for: executeRequest) == .imageRemoved(committed))

        // A daemon restart loses the response cache and confirmation-token
        // memory. The command ID must still adopt the durable terminal record.
        let restartedRuntime = DaemonServiceRuntime(
            baseRoot: baseRoot,
            serviceIdentityResolver: identityResolver,
            managementPolicy: policy
        )
        let restartedEnvelope = await restartedRuntime.handle(executeRequest, client: client)
        guard case .imageRemoved(let restarted) = try restartedEnvelope.successPayload(for: executeRequest) else {
            Issue.record("Expected a typed removal response after restart")
            return
        }
        #expect(restarted.operationID == executeRequest.commandID)
        #expect(restarted.catalogRevision == committed.catalogRevision)
        #expect(!restarted.cleanupPending)

        let refreshRequest = DaemonXPCRequest(payload: .snapshot(.init()))
        let refreshEnvelope = await runtime.handle(refreshRequest, client: client)
        guard case .snapshot(let refreshed) = try refreshEnvelope.successPayload(for: refreshRequest) else {
            Issue.record("Expected a typed snapshot response")
            return
        }
        #expect(refreshed.images.isEmpty)
        #expect(refreshed.revision == committedSnapshot.revision)
    }

    @Test("response validation rejects protocol, correlation, kind, and typed command mismatches")
    func responseValidation() throws {
        let imageID = UUID()
        let request = try removalRequest(
            payload: .preflightImageRemoval(ImageRemovalPreflightRequest(
                imageID: imageID,
                targets: [.catalogRecord]
            ))
        )
        let preflight = ImageRemovalPreflight(
            imageID: imageID,
            catalogRevision: 4,
            resolvedTargets: [],
            blockers: ["blocked"]
        )
        let payload = ImageRemovalPreflightResponse(
            commandID: request.commandID,
            preflight: preflight
        )
        let valid = DaemonXPCResponse.success(for: request, payload: .imageRemovalPrepared(payload))
        #expect(try valid.successPayload(for: request) == .imageRemovalPrepared(payload))

        var wrongVersion = valid
        wrongVersion.protocolVersion += 1
        #expect(throws: DaemonXPCContractError.self) {
            try wrongVersion.validate(for: request)
        }

        var wrongCorrelation = valid
        wrongCorrelation.correlationID = UUID()
        #expect(throws: DaemonXPCContractError.self) {
            try wrongCorrelation.validate(for: request)
        }

        var wrongCommand = valid
        wrongCommand.commandID = UUID()
        #expect(throws: DaemonXPCContractError.self) {
            try wrongCommand.validate(for: request)
        }

        var wrongKind = valid
        wrongKind.kind = .removeImage
        #expect(throws: DaemonXPCContractError.self) {
            try wrongKind.validate(for: request)
        }

        let wrongTypedCommand = DaemonXPCResponse.success(
            for: request,
            payload: .imageRemovalPrepared(ImageRemovalPreflightResponse(
                commandID: UUID(),
                preflight: preflight
            ))
        )
        #expect(throws: DaemonXPCContractError.self) {
            try wrongTypedCommand.successPayload(for: request)
        }
    }

    @Test("typed removal response preserves cleanup-pending audit semantics")
    func cleanupPendingResponseRoundTrip() throws {
        let commandID = UUID()
        let audit = ImageRemovalAuditResult(
            operationID: commandID,
            imageID: UUID(),
            removedTargets: [],
            catalogRevision: 12,
            cleanupPending: true,
            message: "Catalog removal committed; managed staging cleanup remains pending."
        )
        let response = ImageRemovalResponse(
            commandID: commandID,
            auditResult: audit,
            snapshot: ServiceSnapshot(revision: 12)
        )
        let decoded = try JSONDecoder().decode(
            ImageRemovalResponse.self,
            from: JSONEncoder().encode(response)
        )
        #expect(decoded == response)
        #expect(decoded.cleanupPending)
        #expect(decoded.operationID == commandID)
        #expect(decoded.catalogRevision == 12)
    }

    @Test("typed removal response may omit a fresh snapshot without losing its audit")
    func responseWithoutFreshSnapshot() throws {
        let commandID = UUID()
        let audit = ImageRemovalAuditResult(
            operationID: commandID,
            imageID: UUID(),
            removedTargets: [],
            catalogRevision: 13,
            cleanupPending: false,
            message: "Image removed."
        )
        let response = ImageRemovalResponse(
            commandID: commandID,
            auditResult: audit,
            snapshot: nil
        )
        let decoded = try JSONDecoder().decode(
            ImageRemovalResponse.self,
            from: JSONEncoder().encode(response)
        )
        #expect(decoded.auditResult == audit)
        #expect(decoded.snapshot == nil)
    }

    @Test("preflight resolves exact managed targets and confirmed removal commits")
    func removesOnlyConfirmedManagedTargets() async throws {
        let fixture = try await makeRemovalFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root.deletingLastPathComponent()) }
        let library = try ManagedLibrary(root: fixture.root, mounter: nil)
        let preflight = try await library.preflightRemoval(
            ImageRemovalPreflightRequest(
                imageID: fixture.image.id,
                targets: [.catalogRecord, .managedISOCopy, .extractedAssets]
            ),
            activeWorkCount: 0
        )
        #expect(preflight.canExecute)
        #expect(preflight.resolvedTargets.count == 3)
        #expect(preflight.resolvedTargets.filter { $0.ownership == .pxeStudioManaged }.allSatisfy {
            $0.exactPath?.hasPrefix(fixture.root.path) == true
        })

        let result = try await library.executeRemoval(
            confirmationToken: try #require(preflight.confirmationToken),
            operationID: UUID(),
            activeWorkCount: 0
        )
        #expect(!result.cleanupPending)
        #expect(result.removedTargets.count == 3)
        #expect(try await library.catalogSnapshot().images.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: fixture.iso.path))
        #expect(!FileManager.default.fileExists(atPath: fixture.assets.path))
        #expect(FileManager.default.fileExists(atPath: fixture.userSource.path))
    }

    @Test("dependency, active-work, source-location, and user-file blockers are explicit")
    func preflightBlockers() async throws {
        let fixture = try await makeRemovalFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root.deletingLastPathComponent()) }
        let library = try ManagedLibrary(root: fixture.root, mounter: nil)

        let catalogOnly = try await library.preflightRemoval(
            .init(imageID: fixture.image.id, targets: [.catalogRecord]),
            activeWorkCount: 0
        )
        #expect(!catalogOnly.canExecute)
        #expect(catalogOnly.blockers.contains { $0.contains("managed ISO") })
        #expect(catalogOnly.blockers.contains { $0.contains("extracted assets") })

        let locationID = UUID()
        let unsafe = try await library.preflightRemoval(
            .init(
                imageID: fixture.image.id,
                targets: [.sourceLocation(locationID), .userOwnedReferencedFile(locationID)]
            ),
            activeWorkCount: 2
        )
        #expect(!unsafe.canExecute)
        #expect(unsafe.blockers.contains { $0.contains("Active imports") })
        #expect(unsafe.blockers.contains { $0.contains("never deleted") })
        #expect(unsafe.resolvedTargets.contains { $0.ownership == .userOwned && !$0.exists })
    }

    @Test("deleting only extracted assets preserves the ISO and demotes readiness")
    func removesAssetsWithoutDeletingSource() async throws {
        let fixture = try await makeRemovalFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root.deletingLastPathComponent()) }
        let library = try ManagedLibrary(root: fixture.root, mounter: nil)
        let preflight = try await library.preflightRemoval(
            .init(imageID: fixture.image.id, targets: [.extractedAssets]),
            activeWorkCount: 0
        )
        _ = try await library.executeRemoval(
            confirmationToken: try #require(preflight.confirmationToken),
            operationID: UUID(),
            activeWorkCount: 0
        )

        let retained = try #require(try await library.catalogSnapshot().images.first)
        #expect(retained.state == .actionRequired)
        #expect(retained.extractedAssetIntegrityState == .failed)
        #expect(FileManager.default.fileExists(atPath: fixture.iso.path))
        #expect(!FileManager.default.fileExists(atPath: fixture.assets.path))
        #expect(FileManager.default.fileExists(atPath: fixture.userSource.path))
    }

    @Test("a pre-commit fault restores staged managed bytes")
    func restoresFilesBeforeCatalogCommit() async throws {
        let fixture = try await makeRemovalFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root.deletingLastPathComponent()) }
        let library = try ManagedLibrary(
            root: fixture.root,
            mounter: nil,
            faultInjector: { point in
                if point == .validatedPersisted { throw RemovalFault.injected }
            }
        )
        let preflight = try await library.preflightRemoval(
            .init(imageID: fixture.image.id, targets: [.catalogRecord, .managedISOCopy, .extractedAssets]),
            activeWorkCount: 0
        )

        await #expect(throws: RemovalFault.self) {
            try await library.executeRemoval(
                confirmationToken: try #require(preflight.confirmationToken),
                operationID: UUID(),
                activeWorkCount: 0
            )
        }
        #expect(FileManager.default.fileExists(atPath: fixture.iso.path))
        #expect(FileManager.default.fileExists(atPath: fixture.assets.path))
        #expect(FileManager.default.fileExists(atPath: fixture.userSource.path))
    }

    @Test("cancelling a removal before commit restores bytes and records cancellation")
    func cancelledRemovalRestoresFiles() async throws {
        let fixture = try await makeRemovalFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root.deletingLastPathComponent()) }
        let operationID = UUID()
        let library = try ManagedLibrary(
            root: fixture.root,
            mounter: nil,
            faultInjector: { point in
                if point == .removalTargetsStaged { throw CancellationError() }
            }
        )
        let preflight = try await library.preflightRemoval(
            .init(imageID: fixture.image.id, targets: [.catalogRecord, .managedISOCopy, .extractedAssets]),
            activeWorkCount: 0
        )

        await #expect(throws: CancellationError.self) {
            try await library.executeRemoval(
                confirmationToken: try #require(preflight.confirmationToken),
                operationID: operationID,
                activeWorkCount: 0
            )
        }

        #expect(await library.operationRecord(operationID)?.terminalDisposition == .cancelled)
        #expect(try await library.catalogSnapshot().images.map(\.id) == [fixture.image.id])
        #expect(FileManager.default.fileExists(atPath: fixture.iso.path))
        #expect(FileManager.default.fileExists(atPath: fixture.assets.path))
        #expect(FileManager.default.fileExists(atPath: fixture.userSource.path))
    }
}

private enum RemovalFault: Error {
    case injected
}

private struct RemovalManagementVerifier: ManagementAuthorizationVerifying {
    func verifyInitialOwnerProof(_ proof: Data, callerUserIdentifier: UInt32) throws -> String {
        guard proof == Data("approved".utf8), callerUserIdentifier > 0 else {
            throw ServiceError.invalidConfiguration("Removal test authorization rejected.")
        }
        return "removal-test-authorization"
    }
}

private func removalRequest(
    payload: DaemonXPCRequestPayload,
    commandID: UUID = UUID()
) throws -> DaemonXPCRequest {
    DaemonXPCRequest(
        commandID: commandID,
        payload: payload
    )
}

private func makeRemovalFixture() async throws -> (
    root: URL,
    image: ManagedBootImage,
    iso: URL,
    assets: URL,
    userSource: URL
) {
    let parent = FileManager.default.temporaryDirectory
        .appendingPathComponent("PXERemovalTests-\(UUID().uuidString)", isDirectory: true)
    let root = parent.appendingPathComponent("Library", isDirectory: true)
    let imageID = UUID()
    let isoData = Data("iso".utf8)
    let kernelData = Data("kernel".utf8)
    let initrdData = Data("initrd".utf8)
    let iso = root.appendingPathComponent("Images/\(imageID.uuidString).iso")
    let assets = root.appendingPathComponent("Assets/\(imageID.uuidString)", isDirectory: true)
    let kernel = assets.appendingPathComponent("casper/vmlinuz")
    let initrd = assets.appendingPathComponent("casper/initrd")
    let userSource = parent.appendingPathComponent("user-owned.iso")
    try FileManager.default.createDirectory(at: iso.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: kernel.deletingLastPathComponent(), withIntermediateDirectories: true)
    try isoData.write(to: iso)
    try kernelData.write(to: kernel)
    try initrdData.write(to: initrd)
    try Data("user-owned".utf8).write(to: userSource)
    let image = ManagedBootImage(
        id: imageID,
        originalFilename: "ubuntu.iso",
        storedFilename: iso.lastPathComponent,
        byteCount: Int64(isoData.count),
        sha256: removalSHA256(isoData),
        importedAt: Date(),
        classification: ISOClassification(
            family: .ubuntu,
            displayName: "Ubuntu",
            version: "24.04.4",
            architecture: .x86_64,
            supportedFirmware: [.bios, .uefiX64],
            requiredRelativePaths: ["casper/vmlinuz", "casper/initrd"],
            recipeID: "org.pxestudio.ubuntu.lts",
            kernelArguments: ["ip=dhcp", "boot=casper"]
        ),
        state: .ready,
        sourceIntegrityState: .verified,
        sourceIntegrity: .init(byteCount: Int64(isoData.count), sha256: removalSHA256(isoData)),
        extractedAssetIntegrityState: .verified,
        extractedAssetIntegrity: [
            .init(relativePath: "casper/vmlinuz", byteCount: Int64(kernelData.count), sha256: removalSHA256(kernelData)),
            .init(relativePath: "casper/initrd", byteCount: Int64(initrdData.count), sha256: removalSHA256(initrdData)),
        ]
    )
    try await CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        .save(ImageCatalog(revision: 10, images: [image]))
    return (root, image, iso, assets, userSource)
}

private func removalSHA256(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}
