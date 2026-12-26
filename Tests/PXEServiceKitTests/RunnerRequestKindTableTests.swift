import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Runner request-kind disposition table")
struct RunnerRequestKindTableTests {
    private enum ExpectedDisposition: Equatable {
        case lifecycle
        case directDaemon
        case denied
    }

    private struct Row {
        let expectedKind: DaemonXPCRequestKind
        let expectedDisposition: ExpectedDisposition
        let payload: DaemonXPCRequestPayload
    }

    private let client = DaemonXPCClientIdentity(
        processIdentifier: 9_101,
        effectiveUserIdentifier: 501
    )

    private var clientContext: RunnerClientContext {
        RunnerClientContext(
            userIdentifier: client.effectiveUserIdentifier,
            primaryGroupIdentifier: 20,
            account: .init(userName: "operator", groupName: "staff"),
            homeDirectory: URL(fileURLWithPath: "/Users/operator", isDirectory: true)
        )
    }

    @Test("every typed request kind reaches its exact runner disposition")
    func everyTypedRequestKindReachesItsExactRunnerDisposition() throws {
        let allKinds = Set(DaemonXPCRequestKind.allCases)
        let rows = try DaemonXPCRequestKind.allCases.map { kind in
            Row(
                expectedKind: kind,
                expectedDisposition: expectedDisposition(for: kind),
                payload: try representativePayload(for: kind)
            )
        }
        let lifecycleKinds = Set(rows.lazy.compactMap {
            $0.expectedDisposition == .lifecycle ? $0.expectedKind : nil
        })
        let directDaemonKinds = Set(rows.lazy.compactMap {
            $0.expectedDisposition == .directDaemon ? $0.expectedKind : nil
        })
        let deniedKinds = Set(rows.lazy.compactMap {
            $0.expectedDisposition == .denied ? $0.expectedKind : nil
        })
        let intendedSupportedKinds = lifecycleKinds.union(directDaemonKinds)

        #expect(rows.count == DaemonXPCRequestKind.allCases.count)
        #expect(Set(rows.map(\.expectedKind)) == allKinds)
        #expect(lifecycleKinds == [
            .snapshot,
            .start,
            .stop,
            .heartbeat,
            .localTestClientBridgeCapabilities,
            .prepareLocalTestClientBridge,
            .registerLocalTestClientBridge,
            .revokeLocalTestClientBridge,
            .localTestClientBridgeStatus,
            .launchTestClient,
            .stopTestClient,
            .testClientStatus,
            .installMiniTFTPPayload,
            .clearMiniTFTPPayload,
        ])
        #expect(directDaemonKinds == [
            .migrateDataRoot,
            .prepareWindowsSMBSession,
            .completeWindowsSMBSession,
            .revokeWindowsSMBSession,
        ])
        #expect(lifecycleKinds.count == 14)
        #expect(directDaemonKinds.count == 4)
        #expect(intendedSupportedKinds.count == 18)
        #expect(lifecycleKinds.isDisjoint(with: directDaemonKinds))
        #expect(lifecycleKinds.isDisjoint(with: deniedKinds))
        #expect(directDaemonKinds.isDisjoint(with: deniedKinds))
        #expect(intendedSupportedKinds.union(deniedKinds) == allKinds)

        #expect(PrivilegedRunnerLifecycle.handledKinds == lifecycleKinds)
        #expect(RunnerSurface.supportedKinds == intendedSupportedKinds)
        #expect(RunnerSurface.supportedReadOnlyFileHandleKinds.isEmpty)
        #expect(allKinds.allSatisfy {
            !RunnerSurface.supportsReadOnlyFileHandleRoute($0)
        })

        for row in rows {
            let request = DaemonXPCRequest(payload: row.payload)
            #expect(row.payload.kind == row.expectedKind)
            #expect(request.kind == row.expectedKind)

            let admitted = RunnerSurface.admits(
                request,
                client: client,
                resolvedClientContext: clientContext
            )
            switch row.expectedDisposition {
            case .lifecycle, .directDaemon:
                #expect(admitted)
                #expect(RunnerSurface.supports(row.expectedKind))
            case .denied:
                #expect(!admitted)
                #expect(!RunnerSurface.supports(row.expectedKind))
                let response = RunnerSurface.runnerOnlyResponse(for: request)
                guard case .failure(let error) = response.result else {
                    Issue.record("Expected runner-only rejection for \(row.expectedKind).")
                    continue
                }
                #expect(error.code == "runnerOnly")
            }
        }
    }

    @Test("Test Boot launch remains a truthful unavailable lifecycle response")
    func testBootLaunchRemainsUnavailableInLifecycle() async throws {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let lifecycle = PrivilegedRunnerLifecycle(
            proxyDHCP: PrivilegedRunnerProxyDHCPDriver(
                start: { _ in },
                stop: {},
                observation: { date in
                    SupervisedProcessObservation(
                        processIdentifier: nil,
                        isRunning: false,
                        terminationStatus: 0,
                        capturedOutput: "",
                        observedAt: date
                    )
                }
            ),
            miniTFTP: PrivilegedRunnerMiniTFTPDriver(
                install: { _, _, _ in
                    throw ServiceError.invalidConfiguration(
                        "Test Boot must not reach the mini-TFTP installer."
                    )
                },
                clear: { _ in },
                observation: { date in .stopped(at: date) }
            ),
            initializedAt: now
        )
        let request = DaemonXPCRequest(
            issuedAt: now,
            deadline: now.addingTimeInterval(60),
            payload: .launchTestClient(.init(
                interfaceName: "en0",
                firmware: .uefiX64,
                captureImageID: nil
            ))
        )

        #expect(expectedDisposition(for: .launchTestClient) == .lifecycle)
        let response = await lifecycle.handle(
            request,
            client: client,
            resolvedClientContext: nil,
            now: now
        )
        let failure = try #require(response.failure)
        #expect(failure.code == "invalidRequest")
        #expect(failure.message.contains(
            PrivilegedRunnerLifecycle.testBootUnavailableReason
        ))
        #expect(PrivilegedRunnerLifecycle.testBootUnavailableReason.contains(
            "Use the app-owned Local Test Boot client"
        ))
        #expect(PrivilegedRunnerLifecycle.testBootUnavailableReason.contains(
            "qualification capture is a separate control-plane workflow"
        ))
    }

    private func expectedDisposition(
        for kind: DaemonXPCRequestKind
    ) -> ExpectedDisposition {
        switch kind {
        case .snapshot,
             .start,
             .stop,
             .heartbeat,
             .localTestClientBridgeCapabilities,
            .prepareLocalTestClientBridge,
            .registerLocalTestClientBridge,
            .revokeLocalTestClientBridge,
            .localTestClientBridgeStatus,
            .launchTestClient,
             .stopTestClient,
             .testClientStatus,
             .installMiniTFTPPayload,
             .clearMiniTFTPPayload:
            .lifecycle
        case .migrateDataRoot,
             .prepareWindowsSMBSession,
             .completeWindowsSMBSession,
             .revokeWindowsSMBSession:
            .directDaemon
        case .listServiceEvents,
             .listLibrarySources,
             .listRecipePacks,
             .listDownloads,
             .listImageLocations,
             .listCatalogMetadata,
             .mutateCatalogMetadata,
             .bulkMutateImageMetadata,
             .claimManagementOwner,
             .importImage,
             .attachImageLocation,
             .reconcileLibrarySourceObservation,
             .prepareReferencedImage,
             .detachImageLocation,
             .setPrimaryImageLocation,
             .preflightImageRemoval,
             .removeImage,
             .upsertLibrarySource,
             .removeLibrarySource,
             .commitLibrarySourceScan,
             .pruneLibrarySourceDerivedCache,
             .installRecipePack,
             .activateRecipePack,
             .rollbackRecipePack,
             .removeRecipePack,
             .installUserTrustedDownloadSource,
             .removeUserTrustedDownloadSource,
             .createDownloadJob,
             .controlDownloadJob,
             .listQualificationAuthority,
             .acceptQualificationEvidence,
             .revokeQualificationEvidence,
             .acceptQualificationCampaign,
             .revokeQualificationCampaign,
             .diagnostics:
            .denied
        }
    }

    private func representativePayload(
        for kind: DaemonXPCRequestKind
    ) throws -> DaemonXPCRequestPayload {
        let identifier = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let otherIdentifier = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
        let bookmark = Data("representative-bookmark".utf8)
        let digest = String(repeating: "a", count: 64)
        let version = SemanticVersion("1.0.0")!

        switch kind {
        case .snapshot:
            return .snapshot(.init())
        case .listServiceEvents:
            return .listServiceEvents(.init())
        case .listLibrarySources:
            return .listLibrarySources(.init())
        case .listRecipePacks:
            return .listRecipePacks(.init())
        case .listDownloads:
            return .listDownloads(.init())
        case .listImageLocations:
            return .listImageLocations(.init(imageID: identifier))
        case .listCatalogMetadata:
            return .listCatalogMetadata(.init(kind: .profiles))
        case .mutateCatalogMetadata:
            return .mutateCatalogMetadata(.init(
                mutation: .removeProfile(.init(id: identifier, expectedRevision: 1))
            ))
        case .bulkMutateImageMetadata:
            return .bulkMutateImageMetadata(.init(
                imageIDs: [identifier],
                categoryMode: .add,
                categoryIDs: [otherIdentifier]
            ))
        case .claimManagementOwner:
            return .claimManagementOwner(.init(
                authorizationExternalForm: Data(),
                requestsInteractiveAuthorization: true
            ))
        case .start:
            return .start(.init(
                interfaceName: "en0",
                address: "192.0.2.2",
                proxyModeOnly: true,
                qualificationCapture: nil,
                proxyDHCPHostedByRunner: false,
                hostsProxyDHCPForUserAccount: clientContext.account
            ))
        case .stop:
            return .stop(.init(reason: "request-kind disposition table"))
        case .heartbeat:
            return .heartbeat(.init(processIdentifier: client.processIdentifier))
        case .importImage:
            return .importImage(.init(originalFilename: "representative.iso"))
        case .attachImageLocation:
            return .attachImageLocation(.init(
                imageID: identifier,
                expectedRevision: 1,
                originalFilename: "representative.iso",
                bookmarkData: bookmark
            ))
        case .reconcileLibrarySourceObservation:
            return .reconcileLibrarySourceObservation(.init(
                sourceID: identifier,
                observationID: otherIdentifier,
                expectedSourceRevision: 1,
                bookmarkData: bookmark
            ))
        case .prepareReferencedImage:
            return .prepareReferencedImage(.init(
                imageID: identifier,
                referencedLocationID: otherIdentifier,
                expectedCatalogRevision: 1,
                sourceID: identifier,
                observationID: otherIdentifier,
                expectedSourceRevision: 1,
                observationFingerprintSHA256: digest,
                expectedSHA256: digest,
                expectedByteCount: 1
            ))
        case .detachImageLocation:
            return .detachImageLocation(.init(
                imageID: identifier,
                locationID: otherIdentifier,
                expectedRevision: 1
            ))
        case .setPrimaryImageLocation:
            return .setPrimaryImageLocation(.init(
                imageID: identifier,
                locationID: otherIdentifier,
                expectedRevision: 1
            ))
        case .preflightImageRemoval:
            return .preflightImageRemoval(.init(
                imageID: identifier,
                targets: [.catalogRecord]
            ))
        case .removeImage:
            return .removeImage(.init(confirmationToken: identifier))
        case .upsertLibrarySource:
            return .upsertLibrarySource(.init(source: .init(
                id: identifier,
                name: "Representative source",
                bookmarkData: bookmark,
                folderDisplayHint: "Representative source"
            )))
        case .removeLibrarySource:
            return .removeLibrarySource(.init(sourceID: identifier))
        case .commitLibrarySourceScan:
            return .commitLibrarySourceScan(.init(result: .init(
                sourceID: identifier,
                startedAt: Date(timeIntervalSince1970: 1_700_000_000),
                outcome: .completed,
                availability: .available
            )))
        case .pruneLibrarySourceDerivedCache:
            return .pruneLibrarySourceDerivedCache(.init(sourceID: identifier))
        case .installRecipePack:
            return .installRecipePack(.init(
                archive: .init(
                    canonicalManifest: Data("{}".utf8),
                    manifestSHA256: digest,
                    signatureAlgorithm: .ed25519,
                    keyID: "representative-key",
                    signature: Data([1])
                ),
                expectedRevision: 1
            ))
        case .activateRecipePack:
            return .activateRecipePack(.init(
                packID: "representative-pack",
                version: version,
                expectedRevision: 1
            ))
        case .rollbackRecipePack:
            return .rollbackRecipePack(.init(expectedRevision: 1))
        case .removeRecipePack:
            return .removeRecipePack(.init(
                packID: "representative-pack",
                version: version,
                expectedRevision: 1
            ))
        case .installUserTrustedDownloadSource:
            return .installUserTrustedDownloadSource(.init(
                sourceID: identifier,
                displayName: "Representative download",
                sourceURL: URL(string: "https://example.invalid/representative.iso")!,
                provenanceURL: URL(string: "https://example.invalid/provenance")!,
                filename: "representative.iso",
                exactByteCount: 1,
                sha256: digest,
                allowedRedirectHosts: [],
                architecture: .x86_64,
                confirmsLocalUserTrust: true,
                expectedRevision: 1
            ))
        case .removeUserTrustedDownloadSource:
            return .removeUserTrustedDownloadSource(.init(
                sourceID: identifier,
                expectedRevision: 1
            ))
        case .createDownloadJob:
            return .createDownloadJob(.init(
                providerID: "representative-provider",
                providerVersion: version,
                artifactID: "representative-artifact",
                expectedRevision: 1
            ))
        case .controlDownloadJob:
            return .controlDownloadJob(.init(
                jobID: identifier,
                action: .pause,
                expectedRevision: 1
            ))
        case .listQualificationAuthority:
            return .listQualificationAuthority(.init())
        case .acceptQualificationEvidence:
            return .acceptQualificationEvidence(.init(record: qualificationEvidence(
                identifier: identifier,
                campaignID: otherIdentifier,
                digest: digest
            )))
        case .revokeQualificationEvidence:
            return .revokeQualificationEvidence(.init(
                id: identifier,
                reason: "request-kind disposition table"
            ))
        case .acceptQualificationCampaign:
            return .acceptQualificationCampaign(.init(campaign: qualificationCampaign(
                identifier: identifier,
                evidenceIdentifier: otherIdentifier
            )))
        case .revokeQualificationCampaign:
            return .revokeQualificationCampaign(.init(
                id: identifier,
                reason: "request-kind disposition table"
            ))
        case .localTestClientBridgeCapabilities:
            return .localTestClientBridgeCapabilities(.init(interfaceName: "en0", address: "192.0.2.2"))
        case .prepareLocalTestClientBridge:
            return .prepareLocalTestClientBridge(.init(sessionID: identifier,
                deploymentRun: DeploymentRunIdentity(serviceInstanceID: otherIdentifier,
                    publicationGenerationID: identifier, catalogRevision: 1),
                network: .init(interfaceName: "en0", address: "192.0.2.2", network: "192.0.2.0",
                    netmask: "255.255.255.0", prefixLength: 24, httpPort: 8080),
                firmware: .uefiX64, maximumRuntimeSeconds: 30, providerID: digest,
                expectedQEMUExecutablePath: "/opt/reviewed/qemu",
                expectedQEMUCodeDirectoryHashHex: String(repeating: "a", count: 40), expectedQEMUArchitecture: "arm64"))
        case .registerLocalTestClientBridge:
            return .registerLocalTestClientBridge(.init(sessionID: identifier, bridgeID: otherIdentifier,
                launchNonce: identifier, stage: .gatedChild, guardianPID: 101, qemuPID: 102))
        case .revokeLocalTestClientBridge:
            return .revokeLocalTestClientBridge(.init(sessionID: identifier))
        case .localTestClientBridgeStatus:
            return .localTestClientBridgeStatus(.init(sessionID: identifier))
        case .launchTestClient:
            return .launchTestClient(.init(
                interfaceName: "en0",
                firmware: .uefiX64,
                captureImageID: nil
            ))
        case .stopTestClient:
            return .stopTestClient(.init())
        case .testClientStatus:
            return .testClientStatus(.init())
        case .diagnostics:
            return .diagnostics(.init(
                selectedInterface: "en0",
                address: "192.0.2.2"
            ))
        case .migrateDataRoot:
            return .migrateDataRoot(.init(
                targetRoot: clientContext.dataRoot,
                targetUserIdentifier: client.effectiveUserIdentifier
            ))
        case .installMiniTFTPPayload:
            let entry = try MiniTFTPPayloadManifest.Entry(
                relativePath: "undionly.kpxe",
                sha256: digest,
                byteCount: 1
            )
            return .installMiniTFTPPayload(.init(
                manifest: .init(entries: [entry]),
                payloadRoot: clientContext.miniTFTPPayloadRoot
            ))
        case .clearMiniTFTPPayload:
            return .clearMiniTFTPPayload
        case .prepareWindowsSMBSession:
            return .prepareWindowsSMBSession(try windowsSMBFixture().prepare)
        case .completeWindowsSMBSession:
            return .completeWindowsSMBSession(try windowsSMBFixture().complete)
        case .revokeWindowsSMBSession:
            return .revokeWindowsSMBSession(try windowsSMBFixture().revoke)
        }
    }

    private func qualificationEvidence(
        identifier: UUID,
        campaignID: UUID,
        digest: String
    ) -> QualificationEvidenceRecord {
        QualificationEvidenceRecord(
            id: identifier,
            gate: .q0,
            status: .failed,
            dimensions: .init(
                campaignID: campaignID,
                imageFamily: .custom,
                imageSHA256: digest,
                imageByteCount: 1,
                appBuild: "test",
                helperBuild: "test",
                toolchainSHA256: digest,
                generationID: identifier,
                firmware: .uefiX64,
                secureBoot: false,
                machineIdentifier: "request-kind-table",
                topologySHA256: digest,
                clientArchitecture: .x86_64,
                installMode: .manual
            ),
            authorityID: "request-kind-table"
        )
    }

    private func qualificationCampaign(
        identifier: UUID,
        evidenceIdentifier: UUID
    ) -> QualificationCampaignRecord {
        QualificationCampaignRecord(
            id: identifier,
            displayName: "Request-kind table campaign",
            evidenceRecordIDs: [evidenceIdentifier],
            authorityID: "request-kind-table"
        )
    }

    private func windowsSMBFixture() throws -> (
        prepare: DaemonWindowsSMBSessionPreparePayload,
        complete: DaemonWindowsSMBSessionCompletePayload,
        revoke: DaemonWindowsSMBSessionRevokePayload
    ) {
        let sessionID = UUID(uuidString: "12345678-1234-1234-1234-123456789abc")!
        let challengeID = UUID(uuidString: "abcdefab-cdef-cdef-cdef-abcdefabcdef")!
        let expiresAt = Date(timeIntervalSince1970: 2_000_000_000)
        let shareName = "PXEStudio-0123456789abcdef0123456789abcdef"
        let clientBinding = "001122334455"
        let request = try WindowsSMBSessionAdmissionRequest(
            sessionID: sessionID,
            shareName: shareName,
            serverAddress: IPv4Address("192.0.2.10"),
            clientBinding: clientBinding,
            expiresAt: expiresAt
        )
        let admission = try WindowsSMBSessionAdmission(
            sessionID: sessionID,
            shareName: shareName,
            principal: "pxease",
            clientBinding: clientBinding,
            credentialReference: UUID(uuidString: "87654321-4321-4321-4321-cba987654321")!,
            expiresAt: expiresAt
        )
        let digest = String(repeating: "b", count: 64)
        let readProofs = try [
            DaemonWindowsSMBReadProbeProof(
                probeID: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!,
                relativePath: "boot/bcd",
                byteCount: 1,
                sha256: digest
            ),
            DaemonWindowsSMBReadProbeProof(
                probeID: UUID(uuidString: "10000000-0000-0000-0000-000000000002")!,
                relativePath: "setup.exe",
                byteCount: 1,
                sha256: digest
            ),
        ]
        let proof = try DaemonWindowsSMBVerificationProof(
            challengeID: challengeID,
            sessionID: sessionID,
            readProofs: readProofs,
            setupSourceReadAccessErrno: 0,
            writeProbeErrno: EROFS
        )
        return (
            prepare: .init(
                request: request,
                sourceDirectory: URL(fileURLWithPath: "/Users/operator/Windows", isDirectory: true)
            ),
            complete: .init(admission: admission, proof: proof),
            revoke: .init(admission: admission)
        )
    }
}
