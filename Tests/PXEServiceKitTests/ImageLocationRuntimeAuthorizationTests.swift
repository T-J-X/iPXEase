import CryptoKit
import Foundation
import PXECore
import Security
import Testing
@testable import PXEServiceKit

@Suite("Image-location runtime authorization")
struct ImageLocationRuntimeAuthorizationTests {
    @Test("ownerless requests use local-user authority and still fail closed before creating a library")
    func unauthorizedRequestsDoNotCreateLibraryRoot() async throws {
        let parentRoot = FileManager.default.temporaryDirectory.appendingPathComponent(
            "PXEImageLocationRuntimeAuthorizationTests-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: parentRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: parentRoot) }
        let baseRoot = parentRoot.appendingPathComponent("Runtime", isDirectory: true)
        let libraryRoot = baseRoot.appendingPathComponent("Library", isDirectory: true)
        let proof = imageLocationRuntimeAuthorizationProof
        let policy = ManagementOwnerPolicy(
            store: ManagementPolicyStore(
                databaseURL: baseRoot.appendingPathComponent("State/management.sqlite3")
            ),
            verifier: ImageLocationRuntimeAuthorizationVerifier(expectedProof: proof),
            accountResolver: ImageLocationRuntimeAccountResolver()
        )
        let runtime = DaemonServiceRuntime(baseRoot: baseRoot, managementPolicy: policy)
        let owner = DaemonXPCClientIdentity(processIdentifier: 8_101, effectiveUserIdentifier: 501)
        let other = DaemonXPCClientIdentity(processIdentifier: 8_102, effectiveUserIdentifier: 502)
        let imageID = UUID()
        let locationID = UUID()
        let descriptorURL = parentRoot.appendingPathComponent("authorization-probe.iso")
        try Data("authorization-probe".utf8).write(to: descriptorURL)

        let ownerlessResponses = try await authorizationResponses(
            runtime: runtime,
            client: owner,
            imageID: imageID,
            locationID: locationID,
            descriptorURL: descriptorURL
        )
        #expect(ownerlessResponses.count == 4)
        // Local-user authority: without a stored owner the requests proceed
        // past authorization and fail closed at the missing-library boundary;
        // the library root is still not created.
        #expect(ownerlessResponses.allSatisfy { $0.failure?.code == "invalidRequest" })
        #expect(!FileManager.default.fileExists(atPath: libraryRoot.path))

        _ = try await policy.claimInitialOwner(
            operationID: UUID(),
            proof: proof,
            client: owner
        )
        let otherAccountResponses = try await authorizationResponses(
            runtime: runtime,
            client: other,
            imageID: imageID,
            locationID: locationID,
            descriptorURL: descriptorURL
        )
        #expect(otherAccountResponses.count == 4)
        #expect(otherAccountResponses.allSatisfy { $0.failure?.code == "managementOwnerMismatch" })
        #expect(!FileManager.default.fileExists(atPath: libraryRoot.path))
    }

    @Test("the owner can list, attach, and safely detach a redacted reference")
    func ownerAuthorizedDescriptorLifecycleIsRedacted() async throws {
        let fixture = try await ImageLocationRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        _ = try await fixture.policy.claimInitialOwner(
            operationID: UUID(),
            proof: imageLocationRuntimeAuthorizationProof,
            client: fixture.owner
        )
        let runtime = DaemonServiceRuntime(
            baseRoot: fixture.baseRoot,
            managementPolicy: fixture.policy
        )

        let initialRequest = DaemonXPCRequest(
            payload: .listImageLocations(.init(imageID: fixture.image.id))
        )
        let initialResponse = await runtime.handle(initialRequest, client: fixture.owner)
        guard case .imageLocationsListed(let initialListing) = try initialResponse.successPayload(
            for: initialRequest
        ) else {
            Issue.record("Expected an authorized image-location listing response")
            return
        }
        #expect(initialListing.revision == 1)
        #expect(initialListing.locations.map(\.id) == [fixture.image.id])

        let bookmark = try fixture.userOwnedISO.bookmarkData(
            options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        let attachRequest = DaemonXPCRequest(
            commandID: UUID(uuidString: "9A28CBE8-028D-421B-A5B6-7B29DCAFCB10")!,
            payload: .attachImageLocation(.init(
                imageID: fixture.image.id,
                expectedRevision: initialListing.revision,
                originalFilename: fixture.userOwnedISO.lastPathComponent,
                bookmarkData: bookmark,
                volumeIdentifierHint: "External Media · matching-reference.iso"
            ))
        )
        let descriptor = try FileHandle(forReadingFrom: fixture.userOwnedISO)
        defer { try? descriptor.close() }
        let attachResponse = await runtime.attachImageLocation(
            attachRequest,
            readOnlyFileHandle: descriptor,
            client: fixture.owner
        )
        guard case .imageLocationAttached(let attached) = try attachResponse.successPayload(
            for: attachRequest
        ) else {
            Issue.record("Expected an authorized image-location attachment response")
            return
        }
        #expect(attached.commandID == attachRequest.commandID)
        #expect(attached.affectedLocationID == attachRequest.commandID)
        #expect(attached.listing.revision == 2)
        #expect(attached.listing.storageMode == .hybrid)
        #expect(attached.listing.locations.map(\.id) == [fixture.image.id, attachRequest.commandID])
        try expectNoBookmarkAuthority(in: attachResponse, bookmark: bookmark)

        let rawAttached = try await CatalogStore(catalogURL: fixture.catalogURL)
            .listImageLocations(for: fixture.image.id)
        let storedReference = try #require(
            rawAttached.locations.first { $0.id == attachRequest.commandID }
        )
        #expect(storedReference.bookmarkData == bookmark)
        #expect(storedReference.bookmarkSHA256 == OpaqueBookmarkGrant.digest(bookmark))

        let refreshedRequest = DaemonXPCRequest(
            payload: .listImageLocations(.init(imageID: fixture.image.id))
        )
        let refreshedResponse = await runtime.handle(refreshedRequest, client: fixture.owner)
        guard case .imageLocationsListed(let refreshed) = try refreshedResponse.successPayload(
            for: refreshedRequest
        ) else {
            Issue.record("Expected an authorized refreshed image-location listing")
            return
        }
        #expect(refreshed == attached.listing)
        try expectNoBookmarkAuthority(in: refreshedResponse, bookmark: bookmark)

        let detachRequest = DaemonXPCRequest(
            payload: .detachImageLocation(.init(
                imageID: fixture.image.id,
                locationID: attachRequest.commandID,
                expectedRevision: refreshed.revision
            ))
        )
        let detachResponse = await runtime.handle(detachRequest, client: fixture.owner)
        guard case .imageLocationDetached(let detached) = try detachResponse.successPayload(
            for: detachRequest
        ) else {
            Issue.record("Expected an authorized image-location detachment response")
            return
        }
        #expect(detached.commandID == detachRequest.commandID)
        #expect(detached.affectedLocationID == attachRequest.commandID)
        #expect(detached.listing.revision == 3)
        #expect(detached.listing.storageMode == .managed)
        #expect(detached.listing.locations.map(\.id) == [fixture.image.id])
        #expect(FileManager.default.fileExists(atPath: fixture.userOwnedISO.path))
        #expect(try Data(contentsOf: fixture.userOwnedISO) == fixture.canonicalBytes)

        let rawDetached = try await CatalogStore(catalogURL: fixture.catalogURL)
            .listImageLocations(for: fixture.image.id)
        #expect(rawDetached.revision == 3)
        #expect(rawDetached.locations.map(\.id) == [fixture.image.id])
    }

    @Test("primary selection requires a fully stopped and clean data plane")
    func primarySelectionRequiresStoppedDataPlane() {
        #expect(DaemonServiceRuntime.ImageLocationPrimarySelectionState(
            backendState: nil,
            backendHasLease: false,
            backendShareCount: 0,
            runtimeHasLease: false,
            runtimeHasOwner: false,
            cleanupBlocked: false,
            activeWorkCount: 0
        ).isAllowed)
        #expect(DaemonServiceRuntime.ImageLocationPrimarySelectionState(
            backendState: .idle,
            backendHasLease: false,
            backendShareCount: 0,
            runtimeHasLease: false,
            runtimeHasOwner: false,
            cleanupBlocked: false,
            activeWorkCount: 0
        ).isAllowed)

        for state in [
            ServiceRunState.starting,
            .running,
            .stopping,
            .failed,
        ] {
            #expect(!DaemonServiceRuntime.ImageLocationPrimarySelectionState(
                backendState: state,
                backendHasLease: false,
                backendShareCount: 0,
                runtimeHasLease: false,
                runtimeHasOwner: false,
                cleanupBlocked: false,
                activeWorkCount: 0
            ).isAllowed)
        }

        #expect(!DaemonServiceRuntime.ImageLocationPrimarySelectionState(
            backendState: .idle,
            backendHasLease: true,
            backendShareCount: 0,
            runtimeHasLease: false,
            runtimeHasOwner: false,
            cleanupBlocked: false,
            activeWorkCount: 0
        ).isAllowed)
        #expect(!DaemonServiceRuntime.ImageLocationPrimarySelectionState(
            backendState: .idle,
            backendHasLease: false,
            backendShareCount: 1,
            runtimeHasLease: false,
            runtimeHasOwner: false,
            cleanupBlocked: false,
            activeWorkCount: 1
        ).isAllowed)
        #expect(!DaemonServiceRuntime.ImageLocationPrimarySelectionState(
            backendState: .idle,
            backendHasLease: false,
            backendShareCount: 0,
            runtimeHasLease: true,
            runtimeHasOwner: true,
            cleanupBlocked: true,
            activeWorkCount: 0
        ).isAllowed)
    }
}

private func authorizationResponses(
    runtime: DaemonServiceRuntime,
    client: DaemonXPCClientIdentity,
    imageID: UUID,
    locationID: UUID,
    descriptorURL: URL
) async throws -> [DaemonXPCResponse] {
    let listRequest = DaemonXPCRequest(
        payload: .listImageLocations(.init(imageID: imageID))
    )
    let detachRequest = DaemonXPCRequest(
        payload: .detachImageLocation(.init(
            imageID: imageID,
            locationID: locationID,
            expectedRevision: 1
        ))
    )
    let primaryRequest = DaemonXPCRequest(
        payload: .setPrimaryImageLocation(.init(
            imageID: imageID,
            locationID: locationID,
            expectedRevision: 1
        ))
    )
    let attachRequest = DaemonXPCRequest(
        payload: .attachImageLocation(.init(
            imageID: imageID,
            expectedRevision: 1,
            originalFilename: descriptorURL.lastPathComponent,
            bookmarkData: Data("authorization-probe-bookmark".utf8)
        ))
    )
    let descriptor = try FileHandle(forReadingFrom: descriptorURL)
    defer { try? descriptor.close() }

    return [
        await runtime.handle(listRequest, client: client),
        await runtime.attachImageLocation(
            attachRequest,
            readOnlyFileHandle: descriptor,
            client: client
        ),
        await runtime.handle(detachRequest, client: client),
        await runtime.handle(primaryRequest, client: client),
    ]
}

private func expectNoBookmarkAuthority(
    in response: DaemonXPCResponse,
    bookmark: Data
) throws {
    let encoded = try JSONEncoder().encode(response)
    let json = String(decoding: encoded, as: UTF8.self)
    #expect(!json.contains(bookmark.base64EncodedString()))
    #expect(!json.contains("bookmarkData"))
    #expect(!json.contains("bookmarkSHA256"))
}

private let imageLocationRuntimeAuthorizationProof = Data(
    repeating: 0xC7,
    count: MemoryLayout<AuthorizationExternalForm>.size
)

private struct ImageLocationRuntimeAuthorizationVerifier: ManagementAuthorizationVerifying {
    var expectedProof: Data

    func verifyInitialOwnerProof(_ proof: Data, callerUserIdentifier: UInt32) throws -> String {
        guard proof == expectedProof, callerUserIdentifier > 0 else {
            throw ServiceError.invalidConfiguration("Synthetic image-location authorization rejected.")
        }
        return "test-image-location-authorization"
    }
}

private struct ImageLocationRuntimeAccountResolver: LocalAccountIdentityResolving {
    private static let identities: [UInt32: UUID] = [
        501: UUID(uuidString: "D6E429D8-0C13-4E5F-9932-BD21D3458DA9")!,
        502: UUID(uuidString: "7A8290CC-7432-4FCA-884A-DB5D58F36C02")!,
    ]

    func accountIdentifier(for userIdentifier: UInt32) throws -> UUID {
        guard let identity = Self.identities[userIdentifier] else {
            throw ServiceError.managementOwnerMismatch
        }
        return identity
    }
}

private struct ImageLocationRuntimeFixture {
    var parentRoot: URL
    var baseRoot: URL
    var catalogURL: URL
    var policy: ManagementOwnerPolicy
    var owner: DaemonXPCClientIdentity
    var image: ManagedBootImage
    var canonicalBytes: Data
    var userOwnedISO: URL

    static func make() async throws -> Self {
        let parentRoot = FileManager.default.temporaryDirectory.appendingPathComponent(
            "PXEImageLocationRuntimeFixture-\(UUID().uuidString)",
            isDirectory: true
        )
        let baseRoot = parentRoot.appendingPathComponent("Runtime", isDirectory: true)
        let libraryRoot = baseRoot.appendingPathComponent("Library", isDirectory: true)
        _ = try ManagedLibrary(root: libraryRoot, mounter: nil)
        let imageID = UUID(uuidString: "DA00B394-21E7-423A-B95C-31F7B8A917DA")!
        let canonicalBytes = Data((0..<24_576).map { UInt8(truncatingIfNeeded: $0 &* 19) })
        let managedURL = libraryRoot.appendingPathComponent("Images/\(imageID.uuidString).iso")
        try canonicalBytes.write(to: managedURL)
        let image = ManagedBootImage(
            id: imageID,
            originalFilename: "managed-canonical.iso",
            storedFilename: managedURL.lastPathComponent,
            byteCount: Int64(canonicalBytes.count),
            sha256: imageLocationRuntimeSHA256(canonicalBytes),
            importedAt: Date(timeIntervalSince1970: 1_700_000_000),
            classification: .unknown,
            state: .unsupported,
            statusMessage: "Runtime authorization fixture"
        )
        let catalogURL = libraryRoot.appendingPathComponent("catalog.sqlite3")
        try await CatalogStore(catalogURL: catalogURL)
            .save(ImageCatalog(revision: 1, images: [image]))
        let userOwnedISO = parentRoot.appendingPathComponent("matching-reference.iso")
        try canonicalBytes.write(to: userOwnedISO)
        let policy = ManagementOwnerPolicy(
            store: ManagementPolicyStore(
                databaseURL: baseRoot.appendingPathComponent("State/management.sqlite3")
            ),
            verifier: ImageLocationRuntimeAuthorizationVerifier(
                expectedProof: imageLocationRuntimeAuthorizationProof
            ),
            accountResolver: ImageLocationRuntimeAccountResolver()
        )
        return Self(
            parentRoot: parentRoot,
            baseRoot: baseRoot,
            catalogURL: catalogURL,
            policy: policy,
            owner: DaemonXPCClientIdentity(
                processIdentifier: 8_201,
                effectiveUserIdentifier: 501
            ),
            image: image,
            canonicalBytes: canonicalBytes,
            userOwnedISO: userOwnedISO
        )
    }
}

private func imageLocationRuntimeSHA256(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}
