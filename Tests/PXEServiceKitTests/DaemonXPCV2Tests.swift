import Foundation
import Security
import PXECore
import Testing
@testable import PXEServiceKit

private let validManagementAuthorizationProof = Data(
    repeating: 0xA5,
    count: MemoryLayout<AuthorizationExternalForm>.size
)

@Suite("Daemon XPC v19 contract")
struct DaemonXPCV2Tests {
    @Test("typed request and response envelopes round-trip")
    func roundTrip() throws {
        let issuedAt = Date(timeIntervalSince1970: 2_000_000_000)
        let commandID = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let correlationID = UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!
        let request = DaemonXPCRequest(
            commandID: commandID,
            correlationID: correlationID,
            issuedAt: issuedAt,
            deadline: issuedAt.addingTimeInterval(30),
            payload: .heartbeat(.init(processIdentifier: 4_242))
        )
        let snapshot = ServiceSnapshot(revision: 9)
        let response = DaemonXPCResponse.success(
            for: request,
            payload: .heartbeatAccepted(snapshot),
            completedAt: issuedAt.addingTimeInterval(1)
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let decoder = JSONDecoder()
        let decodedRequest = try decoder.decode(DaemonXPCRequest.self, from: encoder.encode(request))
        let decodedResponse = try decoder.decode(DaemonXPCResponse.self, from: encoder.encode(response))
        let decodedPayload = try decodedResponse.successPayload(for: decodedRequest)

        #expect(decodedRequest == request)
        #expect(decodedResponse == response)
        #expect(decodedPayload == .heartbeatAccepted(snapshot))
    }

    @Test("qualification Start retains the protected SMB preparation envelope")
    func qualificationStartDeadline() throws {
        let issuedAt = Date(timeIntervalSince1970: 2_000_000_050)
        let ordinary = DaemonXPCRequest(
            issuedAt: issuedAt,
            payload: .start(DaemonStartPayload(
                interfaceName: "en7",
                address: "192.168.68.107"
            ))
        )
        let qualification = DaemonXPCRequest(
            issuedAt: issuedAt,
            payload: .start(DaemonStartPayload(
                interfaceName: "en7",
                address: "192.168.68.107",
                qualificationCapture: DaemonQualificationCapturePayload(
                    imageID: UUID(uuidString: "B6F0B93D-374A-4E28-B4AF-5C02B5B1B49B")!,
                    firmware: .uefiX64,
                    durationSeconds: 14_400,
                    profileID: UUID(uuidString: "C3C96D96-E455-43FD-B45C-B6351AD553FD")!,
                    windowsSMBMode: .authenticatedSession,
                    clientBinding: "525400600a55"
                )
            ))
        )

        #expect(ordinary.deadline == issuedAt.addingTimeInterval(300))
        #expect(qualification.deadline == issuedAt.addingTimeInterval(600))
        try ordinary.validate(at: issuedAt)
        try qualification.validate(at: issuedAt)
    }

    @Test("catalog metadata mutation envelopes preserve their typed payload")
    func catalogMetadataMutationRoundTrip() throws {
        let timestamp = Date(timeIntervalSince1970: 2_000_000_100)
        let profile = BootProfile(
            id: UUID(uuidString: "3194B6C1-7591-4EC3-9B85-658611EC2A2D")!,
            name: "Ubuntu",
            imageID: UUID(uuidString: "D5A752B7-5E1D-468F-8F54-C17D5C4D4E85")!,
            isDefault: true,
            createdAt: timestamp,
            updatedAt: timestamp
        )
        let request = DaemonXPCRequest(
            issuedAt: timestamp,
            deadline: timestamp.addingTimeInterval(30),
            payload: .mutateCatalogMetadata(.init(mutation: .upsertProfile(profile)))
        )
        let response = DaemonXPCResponse.success(
            for: request,
            payload: .catalogMetadataMutated(.init(
                revision: 12,
                kind: .profiles,
                recordIdentifier: profile.id.uuidString,
                action: .upsert
            )),
            completedAt: timestamp.addingTimeInterval(1)
        )
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let decodedRequest = try decoder.decode(DaemonXPCRequest.self, from: encoder.encode(request))
        let decodedResponse = try decoder.decode(DaemonXPCResponse.self, from: encoder.encode(response))

        #expect(decodedRequest == request)
        #expect(decodedResponse == response)
        #expect(try decodedResponse.successPayload(for: decodedRequest) == .catalogMetadataMutated(.init(
            revision: 12,
            kind: .profiles,
            recordIdentifier: profile.id.uuidString,
            action: .upsert
        )))
    }

    @Test("profile deletion and ordering preserve optimistic revisions over XPC")
    func profileRevisionMutationRoundTrip() throws {
        let timestamp = Date(timeIntervalSince1970: 2_000_000_150)
        let firstID = UUID(uuidString: "7B0DF2B5-C8EB-4B98-B519-748C26BEE07E")!
        let secondID = UUID(uuidString: "CD9A55C5-7C5D-40F6-B014-23A8A3F48065")!
        let payloads: [DaemonXPCRequestPayload] = [
            .mutateCatalogMetadata(.init(mutation: .removeProfile(.init(
                id: firstID,
                expectedRevision: 11
            )))),
            .mutateCatalogMetadata(.init(mutation: .reorderProfiles(.init(entries: [
                .init(id: secondID, expectedRevision: 8),
                .init(id: firstID, expectedRevision: 11),
            ])))),
        ]
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        for payload in payloads {
            let request = DaemonXPCRequest(
                issuedAt: timestamp,
                deadline: timestamp.addingTimeInterval(30),
                payload: payload
            )
            let decoded = try decoder.decode(DaemonXPCRequest.self, from: encoder.encode(request))
            #expect(decoded == request)
            try decoded.validate(at: timestamp)
        }
    }

    @Test("bulk metadata request and ordered per-target result preserve the command identity")
    func bulkMetadataRoundTrip() throws {
        let first = UUID()
        let second = UUID()
        let request = DaemonXPCRequest(payload: .bulkMutateImageMetadata(.init(
            imageIDs: [first, second],
            categoryMode: .add,
            categoryIDs: [UUID()],
            tagMode: .replace,
            tagIDs: []
        )))
        let decoded = try JSONDecoder().decode(
            DaemonXPCRequest.self,
            from: JSONEncoder().encode(request)
        )
        #expect(decoded == request)
        try decoded.validate()

        guard case .bulkMutateImageMetadata(let bulkRequest) = request.payload else {
            Issue.record("Expected a bulk metadata request")
            return
        }
        let result = PXECore.ImageMetadataBulkResult(
            commandID: request.commandID,
            catalogRevision: 12,
            outcomes: [
                .init(imageID: first, status: .succeeded, categoryCount: 1),
                .init(imageID: second, status: .failed, message: "Image unavailable"),
            ]
        )
        let response = DaemonXPCResponse.success(
            for: request,
            payload: .imageMetadataBulkMutated(result)
        )
        try response.validate(for: request)
        try result.validate(for: bulkRequest)
    }

    @Test("recipe-pack lifecycle envelopes are typed, revisioned, and command-bound")
    func recipePackLifecycleRoundTrip() throws {
        let version = try #require(SemanticVersion("2.0.0"))
        let archive = RecipePackArchive(
            canonicalManifest: Data("{}".utf8),
            manifestSHA256: String(repeating: "0", count: 64),
            signatureAlgorithm: .ed25519,
            keyID: "publisher-key",
            signature: Data(repeating: 7, count: 64)
        )
        let requestPayloads: [DaemonXPCRequestPayload] = [
            .listRecipePacks(.init()),
            .installRecipePack(.init(archive: archive, expectedRevision: 4)),
            .activateRecipePack(.init(packID: "org.example.pack", version: version, expectedRevision: 4)),
            .rollbackRecipePack(.init(expectedRevision: 4)),
            .removeRecipePack(.init(packID: "org.example.pack", version: version, expectedRevision: 4)),
        ]

        for payload in requestPayloads {
            let request = DaemonXPCRequest(payload: payload)
            let decoded = try JSONDecoder().decode(
                DaemonXPCRequest.self,
                from: JSONEncoder().encode(request)
            )
            #expect(decoded == request)
            try decoded.validate()

            let listing = RecipePackListing(revision: 5)
            let result = RecipePackMutationResult(commandID: request.commandID, listing: listing)
            let responsePayload: DaemonXPCResponsePayload = switch payload {
            case .listRecipePacks: .recipePacksListed(listing)
            case .installRecipePack: .recipePackInstalled(result)
            case .activateRecipePack: .recipePackActivated(result)
            case .rollbackRecipePack: .recipePackRolledBack(result)
            case .removeRecipePack: .recipePackRemoved(result)
            default: fatalError("Unexpected recipe-pack request")
            }
            let response = DaemonXPCResponse.success(for: request, payload: responsePayload)
            try response.validate(for: request)

            if payload.kind != .listRecipePacks {
                var mismatched = result
                mismatched.commandID = UUID()
                let mismatchedPayload: DaemonXPCResponsePayload = switch payload {
                case .installRecipePack: .recipePackInstalled(mismatched)
                case .activateRecipePack: .recipePackActivated(mismatched)
                case .rollbackRecipePack: .recipePackRolledBack(mismatched)
                case .removeRecipePack: .recipePackRemoved(mismatched)
                default: fatalError("Unexpected recipe-pack mutation")
                }
                #expect(throws: RecipePackError.self) {
                    try DaemonXPCResponse.success(for: request, payload: mismatchedPayload)
                        .validate(for: request)
                }
            }
        }
    }

    @Test("download listing and lifecycle envelopes are typed, revisioned, and command-bound")
    func downloadLifecycleRoundTrip() throws {
        let provider = DownloadProviderManifest.builtInUbuntu
        let artifact = try #require(provider.artifacts.first)
        let listing = DownloadListing(
            revision: 5,
            providers: [provider],
            providerManifestSHA256: [
                provider.providerID: try DownloadProviderManifest.verifiedBuiltInUbuntu().manifestSHA256,
            ]
        )
        let requestPayloads: [DaemonXPCRequestPayload] = [
            .listDownloads(.init()),
            .createDownloadJob(.init(
                providerID: provider.providerID,
                providerVersion: provider.version,
                artifactID: artifact.id,
                expectedRevision: 5
            )),
            .controlDownloadJob(.init(jobID: UUID(), action: .cancel, expectedRevision: 5)),
        ]

        for payload in requestPayloads {
            let request = DaemonXPCRequest(payload: payload)
            let decoded = try JSONDecoder().decode(
                DaemonXPCRequest.self,
                from: JSONEncoder().encode(request)
            )
            #expect(decoded == request)
            try decoded.validate()

            let result = DownloadJobMutationResult(commandID: request.commandID, listing: listing)
            let responsePayload: DaemonXPCResponsePayload = switch payload {
            case .listDownloads: .downloadsListed(listing)
            case .createDownloadJob: .downloadJobCreated(result)
            case .controlDownloadJob: .downloadJobControlled(result)
            default: fatalError("Unexpected download request")
            }
            let response = DaemonXPCResponse.success(for: request, payload: responsePayload)
            try response.validate(for: request)

            if payload.kind != .listDownloads {
                var mismatched = result
                mismatched.commandID = UUID()
                let mismatchedPayload: DaemonXPCResponsePayload = switch payload {
                case .createDownloadJob: .downloadJobCreated(mismatched)
                case .controlDownloadJob: .downloadJobControlled(mismatched)
                default: fatalError("Unexpected download mutation")
                }
                #expect(throws: DownloadProviderError.self) {
                    try DaemonXPCResponse.success(for: request, payload: mismatchedPayload)
                        .validate(for: request)
                }
            }
        }
    }

    @Test("user-trusted source install and removal envelopes remain typed and command-bound")
    func userTrustedSourceLifecycleRoundTrip() throws {
        let sourceID = UUID(uuidString: "78000000-0000-0000-0000-000000000001")!
        let install = UserTrustedDownloadSourceInstallRequest(
            sourceID: sourceID,
            displayName: "Custom installer",
            sourceURL: URL(string: "https://downloads.example/custom.iso")!,
            provenanceURL: URL(string: "https://downloads.example/custom")!,
            exactByteCount: 8_589_934_592,
            sha256: String(repeating: "b", count: 64),
            allowedRedirectHosts: ["downloads.example"],
            architecture: .x86_64,
            family: .custom,
            trustedAt: Date(timeIntervalSince1970: 1_800_000_000),
            confirmsLocalUserTrust: true,
            expectedRevision: 5
        )
        let payloads: [DaemonXPCRequestPayload] = [
            .installUserTrustedDownloadSource(install),
            .removeUserTrustedDownloadSource(.init(sourceID: sourceID, expectedRevision: 5)),
        ]
        let listing = DownloadListing(revision: 5)

        for payload in payloads {
            let request = DaemonXPCRequest(payload: payload)
            let decoded = try JSONDecoder().decode(
                DaemonXPCRequest.self,
                from: JSONEncoder().encode(request)
            )
            #expect(decoded == request)
            try decoded.validate()

            let result = DownloadSourceMutationResult(commandID: request.commandID, listing: listing)
            let responsePayload: DaemonXPCResponsePayload = switch payload {
            case .installUserTrustedDownloadSource:
                .userTrustedDownloadSourceInstalled(result)
            case .removeUserTrustedDownloadSource:
                .userTrustedDownloadSourceRemoved(result)
            default:
                fatalError("Unexpected user-source request")
            }
            let response = DaemonXPCResponse.success(for: request, payload: responsePayload)
            try response.validate(for: request)

            var mismatched = result
            mismatched.commandID = UUID()
            let mismatchedPayload: DaemonXPCResponsePayload = switch payload {
            case .installUserTrustedDownloadSource:
                .userTrustedDownloadSourceInstalled(mismatched)
            case .removeUserTrustedDownloadSource:
                .userTrustedDownloadSourceRemoved(mismatched)
            default:
                fatalError("Unexpected user-source request")
            }
            #expect(throws: DownloadProviderError.self) {
                try DaemonXPCResponse.success(for: request, payload: mismatchedPayload)
                    .validate(for: request)
            }
        }
    }

    @Test("maximum download history remains below the XPC response cap")
    func maximumDownloadListingIsTransportBounded() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_175)
        let provider = DownloadProviderManifest.builtInUbuntu
        let verified = try DownloadProviderManifest.verifiedBuiltInUbuntu()
        let artifact = try #require(provider.artifacts.first)
        let userProviders = try (0..<(DownloadListing.maximumProviders - 1)).map { index in
            try UserTrustedDownloadSourceInstallRequest(
                displayName: "Bounded user source \(index)",
                sourceURL: URL(string: "https://downloads\(index).example/image.iso")!,
                provenanceURL: URL(string: "https://downloads\(index).example/releases/image")!,
                exactByteCount: 4_294_967_296,
                sha256: String(format: "%064x", index + 1),
                allowedRedirectHosts: ["downloads\(index).example"],
                architecture: .x86_64,
                trustedAt: now,
                confirmsLocalUserTrust: true,
                expectedRevision: 42
            ).verifiedProvider()
        }
        let events = (0..<DownloadJob.maximumEvents).map { index in
            DownloadJobEvent(
                sequence: UInt64(index),
                timestamp: now.addingTimeInterval(Double(index)),
                kind: index == DownloadJob.maximumEvents - 1 ? .failed : .progress,
                message: String(repeating: "x", count: 1_024)
            )
        }
        let jobs = (0..<DownloadListing.maximumJobs).map { index in
            let jobID = UUID()
            return DownloadJob(
                id: jobID,
                providerID: provider.providerID,
                providerVersion: provider.version,
                providerManifestSHA256: verified.manifestSHA256,
                artifactID: artifact.id,
                artifactDisplayName: artifact.displayName,
                filename: artifact.filename,
                destinationMode: .downloadOnly,
                automaticallyImport: false,
                state: .failed,
                expectedByteCount: artifact.byteCount,
                expectedSHA256: artifact.sha256,
                sourceID: "source-\(index)",
                sourceURL: URL(string: "https://releases.ubuntu.com/\(String(repeating: "p", count: 1_800))/image.iso"),
                stagingRelativePath: "jobs/\(jobID.uuidString).part",
                createdAt: now,
                updatedAt: now.addingTimeInterval(20),
                completedAt: now.addingTimeInterval(20),
                failureCode: "syntheticFailure",
                failureMessage: String(repeating: "f", count: 2_048),
                events: events
            )
        }
        let listing = DownloadListing(
            revision: 42,
            providers: [provider] + userProviders.map(\.manifest),
            providerManifestSHA256: Dictionary(uniqueKeysWithValues:
                [(provider.providerID, verified.manifestSHA256)] +
                userProviders.map { ($0.manifest.providerID, $0.manifestSHA256) }
            ),
            jobs: jobs
        )
        try listing.validate()
        let request = DaemonXPCRequest(payload: .listDownloads(.init()))
        let response = DaemonXPCResponse.success(for: request, payload: .downloadsListed(listing))

        try response.validate(for: request)
        #expect(try JSONEncoder().encode(response).count < 2 * 1_024 * 1_024)
    }

    @Test("maximum valid metadata pages remain below the XPC envelope cap")
    func maximumCatalogMetadataPageIsTransportBounded() throws {
        let timestamp = Date(timeIntervalSince1970: 2_000_000_200)
        let escapedArgument = String(repeating: "\\", count: 1_024)
        let escapedScript = String(repeating: "\\", count: 65_536)
        let profiles = (0..<CatalogMetadataListingRequest.maximumLimit).map { index in
            BootProfile(
                name: "Bounded \(index)",
                imageID: UUID(),
                kernelArguments: Array(repeating: escapedArgument, count: 64),
                customScript: escapedScript,
                createdAt: timestamp,
                updatedAt: timestamp
            )
        }
        try profiles.forEach { try $0.validateForPersistence() }
        let request = DaemonXPCRequest(
            issuedAt: timestamp,
            deadline: timestamp.addingTimeInterval(30),
            payload: .listCatalogMetadata(.init(kind: .profiles))
        )
        let response = DaemonXPCResponse.success(
            for: request,
            payload: .catalogMetadataListed(.init(
                revision: 9,
                values: .profiles(profiles)
            )),
            completedAt: timestamp.addingTimeInterval(1)
        )

        try response.validate(for: request)
        #expect(try JSONEncoder().encode(response).count < 2 * 1_024 * 1_024)
    }

    @Test("metadata page requests and responses reject inconsistent bounds")
    func catalogMetadataPageValidation() throws {
        let now = Date()
        let oversized = DaemonXPCRequest(
            issuedAt: now,
            payload: .listCatalogMetadata(.init(
                kind: .profiles,
                limit: CatalogMetadataListingRequest.maximumLimit + 1
            ))
        )
        #expect(throws: CatalogMetadataContractError.self) {
            try oversized.validate(at: now)
        }

        let request = DaemonXPCRequest(
            issuedAt: now,
            payload: .listCatalogMetadata(.init(kind: .profiles, limit: 2))
        )
        let mismatched = DaemonXPCResponse.success(
            for: request,
            payload: .catalogMetadataListed(.init(revision: 1, values: .tags([]))),
            completedAt: now
        )
        #expect(throws: CatalogMetadataContractError.self) {
            try mismatched.validate(for: request)
        }
    }

    @Test("library-source request and response surfaces reject malformed transport bounds")
    func librarySourceTransportValidation() throws {
        let now = Date()
        let source = LibrarySource(
            name: "media",
            bookmarkData: Data("source-bookmark".utf8),
            folderDisplayHint: "media"
        )
        let image = DiscoveredLibraryImage(
            id: UUID(),
            sourceID: source.id,
            relativePath: "Ubuntu.iso",
            filename: "Ubuntu.iso",
            byteCount: 12_345,
            modificationDate: now
        )
        try source.validateForPersistence()
        try image.validateForPersistence()

        let oversized = DaemonXPCRequest(
            issuedAt: now,
            payload: .listLibrarySources(.init(imageLimit: LibrarySourceListingRequest.maximumImageLimit + 1))
        )
        #expect(throws: LibrarySourceContractError.self) {
            try oversized.validate()
        }

        let request = DaemonXPCRequest(
            issuedAt: now,
            payload: .listLibrarySources(.init(sourceID: source.id, imageLimit: 1))
        )
        try request.validate()
        let response = DaemonXPCResponse.success(
            for: request,
            payload: .librarySourcesListed(.init(sources: [source], images: [image])),
            completedAt: now.addingTimeInterval(1)
        )
        try response.validate(for: request)

        let overflow = DaemonXPCResponse.success(
            for: request,
            payload: .librarySourcesListed(.init(
                sources: [source],
                images: [image, image]
            ))
        )
        #expect(throws: LibrarySourceContractError.self) {
            try overflow.validate(for: request)
        }

        let otherSource = UUID()
        let wrongFilter = DaemonXPCResponse.success(
            for: request,
            payload: .librarySourcesListed(.init(
                sources: [source],
                images: [.init(
                    id: UUID(),
                    sourceID: otherSource,
                    relativePath: "Wrong.iso",
                    filename: "Wrong.iso",
                    byteCount: 12_345,
                    modificationDate: now
                )]
            ))
        )
        #expect(throws: LibrarySourceContractError.self) {
            try wrongFilter.validate(for: request)
        }

        let zeroRevision = DaemonXPCRequest(
            issuedAt: now,
            payload: .removeLibrarySource(.init(sourceID: source.id, expectedRevision: 0))
        )
        #expect(throws: LibrarySourceContractError.self) {
            try zeroRevision.validate()
        }

        let removeRequest = DaemonXPCRequest(
            issuedAt: now,
            payload: .removeLibrarySource(.init(sourceID: source.id))
        )
        try removeRequest.validate()
        let validRemoved = DaemonXPCResponse.success(
            for: removeRequest,
            payload: .librarySourceRemoved(.init(
                sources: [source],
                images: [image]
            ))
        )
        try validRemoved.validate(for: removeRequest)
        #expect(throws: LibrarySourceContractError.self) {
            try DaemonXPCResponse.success(
                for: removeRequest,
                payload: .librarySourceRemoved(.init(sources: [source, source], images: [image]))
            ).validate(for: removeRequest)
        }
        #expect(throws: LibrarySourceContractError.self) {
            try DaemonXPCResponse.success(
                for: removeRequest,
                payload: .librarySourceRemoved(.init(
                    sources: [source],
                    images: [DiscoveredLibraryImage(
                        id: UUID(),
                        sourceID: UUID(),
                        relativePath: "Wrong.iso",
                        filename: "Wrong.iso",
                        byteCount: 1,
                        modificationDate: now
                    )]
                ))
            ).validate(for: removeRequest)
        }

        let committedRequest = DaemonXPCRequest(
            issuedAt: now,
            payload: .commitLibrarySourceScan(.init(result: LibrarySourceScanResult(
                sourceID: source.id,
                startedAt: now,
                outcome: .completed,
                availability: .available,
                images: [image],
                visitedEntryCount: 1
            )))
        )
        try committedRequest.validate()
        let mismatchedCommit = DaemonXPCResponse.success(
            for: committedRequest,
            payload: .librarySourceScanCommitted(.init(
                sources: [source],
                images: [.init(
                    id: UUID(),
                    sourceID: otherSource,
                    relativePath: "Wrong.iso",
                    filename: "Wrong.iso",
                    byteCount: 12_345,
                    modificationDate: now
                )]
            ))
        )
        #expect(throws: LibrarySourceContractError.self) {
            try mismatchedCommit.validate(for: committedRequest)
        }

        let pruneRequest = DaemonXPCRequest(
            issuedAt: now,
            payload: .pruneLibrarySourceDerivedCache(.init(
                sourceID: source.id,
                expectedSourceRevision: 1
            ))
        )
        try pruneRequest.validate()
        let pruned = DaemonXPCResponse.success(
            for: pruneRequest,
            payload: .librarySourceDerivedCachePruned(.init(
                commandID: pruneRequest.commandID,
                sourceID: source.id,
                expectedSourceRevision: 1,
                prunedFileCount: 1,
                prunedByteCount: 4,
                cacheWasPresent: true
            ))
        )
        try pruned.validate(for: pruneRequest)
        #expect(throws: LibrarySourceContractError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .pruneLibrarySourceDerivedCache(.init(
                    sourceID: source.id,
                    expectedSourceRevision: 0
                ))
            ).validate()
        }
    }

    @Test("management owner claims reject malformed proof envelopes at request validation")
    func managementOwnerClaimValidation() throws {
        let now = Date()
        let valid = DaemonXPCRequest(
            issuedAt: now,
            payload: .claimManagementOwner(.init(authorizationExternalForm: validManagementAuthorizationProof))
        )
        try valid.validate()

        let invalidShort = DaemonXPCRequest(
            issuedAt: now,
            payload: .claimManagementOwner(.init(authorizationExternalForm: Data()))
        )
        #expect(throws: ServiceError.self) {
            try invalidShort.validate()
        }

        let invalidLong = DaemonXPCRequest(
            issuedAt: now,
            payload: .claimManagementOwner(.init(authorizationExternalForm: Data(
                repeating: 0xA5,
                count: validManagementAuthorizationProof.count + 1
            )))
        )
        #expect(throws: ServiceError.self) {
            try invalidLong.validate()
        }

        let interactive = DaemonXPCRequest(
            issuedAt: now,
            payload: .claimManagementOwner(.init(
                authorizationExternalForm: Data(),
                requestsInteractiveAuthorization: true
            ))
        )
        try interactive.validate()

        let interactiveWithProof = DaemonXPCRequest(
            issuedAt: now,
            payload: .claimManagementOwner(.init(
                authorizationExternalForm: validManagementAuthorizationProof,
                requestsInteractiveAuthorization: true
            ))
        )
        #expect(throws: ServiceError.self) {
            try interactiveWithProof.validate()
        }
    }

    @Test("library-source mutation responses must respect source listing contract")
    func librarySourceMutationResponsesAreValidated() throws {
        let now = Date()
        let source = LibrarySource(
            name: "media",
            bookmarkData: Data("source-bookmark".utf8),
            folderDisplayHint: "media",
            sortOrder: 0
        )
        let upsertRequest = DaemonXPCRequest(
            issuedAt: now,
            payload: .upsertLibrarySource(.init(source: source))
        )
        try upsertRequest.validate()
        let decodedUpsertRequest = try JSONDecoder().decode(
            DaemonXPCRequest.self,
            from: JSONEncoder().encode(upsertRequest)
        )
        #expect(decodedUpsertRequest == upsertRequest)
        let upsertResponse = DaemonXPCResponse.success(
            for: upsertRequest,
            payload: .librarySourceUpserted(.init(sources: [source], images: []))
        )
        try upsertResponse.validate(for: upsertRequest)

        let omittedSource = DaemonXPCResponse.success(
            for: upsertRequest,
            payload: .librarySourceUpserted(.init(sources: [], images: []))
        )
        #expect(throws: LibrarySourceContractError.self) {
            try omittedSource.validate(for: upsertRequest)
        }

        let duplicate = DaemonXPCResponse.success(
            for: upsertRequest,
            payload: .librarySourceUpserted(.init(sources: [source, source], images: []))
        )
        #expect(throws: LibrarySourceContractError.self) {
            try duplicate.validate(for: upsertRequest)
        }

        let otherImage = DiscoveredLibraryImage(
            id: UUID(),
            sourceID: UUID(),
            relativePath: "Untracked.iso",
            filename: "Untracked.iso",
            byteCount: 1_024,
            modificationDate: now
        )
        let unboundImage = DaemonXPCResponse.success(
            for: upsertRequest,
            payload: .librarySourceUpserted(.init(
                sources: [source],
                images: [otherImage]
            ))
        )
        #expect(throws: LibrarySourceContractError.self) {
            try unboundImage.validate(for: upsertRequest)
        }
    }

    @Test("referenced-image preparation is descriptor-routed, deadline-bounded, and response-bound")
    func referencedImagePreparationTransportContract() throws {
        let issuedAt = Date(timeIntervalSince1970: 2_000_000_250)
        let imageID = UUID(uuidString: "C2000000-0000-0000-0000-000000000001")!
        let referencedLocationID = UUID(uuidString: "C2000000-0000-0000-0000-000000000002")!
        let managedLocationID = UUID(uuidString: "C2000000-0000-0000-0000-000000000003")!
        let sourceID = UUID(uuidString: "C2000000-0000-0000-0000-000000000004")!
        let observationID = UUID(uuidString: "C2000000-0000-0000-0000-000000000005")!
        let profileID = UUID(uuidString: "C2000000-0000-0000-0000-000000000006")!
        let fingerprint = String(repeating: "a", count: 64)
        let sha256 = String(repeating: "b", count: 64)
        let preparation = ReferencedImagePreparationRequest(
            imageID: imageID,
            referencedLocationID: referencedLocationID,
            expectedCatalogRevision: 17,
            sourceID: sourceID,
            observationID: observationID,
            expectedSourceRevision: 9,
            observationFingerprintSHA256: fingerprint,
            expectedSHA256: sha256,
            expectedByteCount: 6_655_619_072,
            preferredDisplayName: "Ubuntu Server"
        )
        let request = DaemonXPCRequest(
            issuedAt: issuedAt,
            payload: .prepareReferencedImage(preparation)
        )
        try request.validate(at: issuedAt)
        #expect(request.kind == .prepareReferencedImage)
        #expect(request.kind.workClass == .importDescriptor)
        #expect(request.deadline == issuedAt.addingTimeInterval(7_200))

        let encodedRequest = try JSONEncoder().encode(request)
        let decodedRequest = try JSONDecoder().decode(DaemonXPCRequest.self, from: encodedRequest)
        #expect(decodedRequest == request)
        let requestJSON = String(decoding: encodedRequest, as: UTF8.self)
        #expect(!requestJSON.contains("bookmark"))
        #expect(!requestJSON.contains("absolutePath"))

        let result = ReferencedImagePreparationResult(
            commandID: request.commandID,
            imageID: imageID,
            referencedLocationID: referencedLocationID,
            managedLocationID: managedLocationID,
            sourceID: sourceID,
            observationID: observationID,
            sourceRevision: preparation.expectedSourceRevision,
            observationFingerprintSHA256: fingerprint,
            contentSHA256: sha256,
            verifiedByteCount: preparation.expectedByteCount,
            storedFilename: "ubuntu-24.04-live-server-amd64.iso",
            catalogRevision: preparation.expectedCatalogRevision + 1,
            status: .ready,
            profileID: profileID
        )
        let response = DaemonXPCResponse.success(
            for: request,
            payload: .referencedImagePrepared(result),
            completedAt: issuedAt.addingTimeInterval(30)
        )
        try response.validate(for: request)
        #expect(
            try JSONDecoder().decode(
                DaemonXPCResponse.self,
                from: JSONEncoder().encode(response)
            ) == response
        )

        var mismatchedResult = result
        mismatchedResult.sourceRevision += 1
        #expect(throws: ReferencedImagePreparationContractError.self) {
            try DaemonXPCResponse.success(
                for: request,
                payload: .referencedImagePrepared(mismatchedResult),
                completedAt: issuedAt.addingTimeInterval(30)
            ).validate(for: request)
        }

        mismatchedResult = result
        mismatchedResult.commandID = UUID()
        #expect(throws: ReferencedImagePreparationContractError.self) {
            try DaemonXPCResponse.success(
                for: request,
                payload: .referencedImagePrepared(mismatchedResult),
                completedAt: issuedAt.addingTimeInterval(30)
            ).validate(for: request)
        }
    }

    @Test("service-event replay envelopes are typed, bounded, and cursor validated")
    func serviceEventReplayContract() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_300)
        let journalID = UUID()
        let listingRequest = ServiceEventListingRequest(limit: ServiceEventListingRequest.maximumLimit)
        let request = DaemonXPCRequest(
            issuedAt: now,
            deadline: now.addingTimeInterval(30),
            payload: .listServiceEvents(listingRequest)
        )
        let events = (1...ServiceEventListingRequest.maximumLimit).map { index in
            ServiceEvent(
                sequence: UInt64(index),
                timestamp: now.addingTimeInterval(Double(index)),
                payload: .log(level: .information, message: String(repeating: "x", count: 4_096))
            )
        }
        let page = ServiceEventPage(
            journalID: journalID,
            events: events,
            cursor: .init(journalID: journalID, afterSequence: UInt64(events.count)),
            oldestAvailableSequence: 1,
            latestSequence: UInt64(events.count),
            hasMore: false
        )
        let response = DaemonXPCResponse.success(
            for: request,
            payload: .serviceEventsListed(page),
            completedAt: now.addingTimeInterval(1)
        )

        try response.validate(for: request)
        let encoded = try JSONEncoder().encode(response)
        #expect(encoded.count < 2 * 1_024 * 1_024)
        #expect(try JSONDecoder().decode(DaemonXPCResponse.self, from: encoded) == response)

        let oversized = DaemonXPCRequest(
            issuedAt: now,
            deadline: now.addingTimeInterval(30),
            payload: .listServiceEvents(.init(limit: ServiceEventListingRequest.maximumLimit + 1))
        )
        #expect(throws: ServiceEventContractError.self) {
            try oversized.validate(at: now)
        }

        var mismatchedPage = page
        mismatchedPage.cursor.afterSequence -= 1
        let mismatched = DaemonXPCResponse.success(
            for: request,
            payload: .serviceEventsListed(mismatchedPage),
            completedAt: now.addingTimeInterval(1)
        )
        #expect(throws: ServiceEventContractError.self) {
            try mismatched.validate(for: request)
        }
    }

    @Test("runtime replays the same durable service-event stream after restart")
    func runtimeServiceEventReplayIsDurable() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-runtime-events-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let journal = ServiceEventJournal(
            databaseURL: root.appendingPathComponent("State/service-events.sqlite3")
        )
        let event = try await journal.append(
            .stateChanged(.running),
            timestamp: Date(timeIntervalSince1970: 2_000_000_400)
        )
        let client = DaemonXPCClientIdentity(processIdentifier: 81, effectiveUserIdentifier: 501)
        let request = DaemonXPCRequest(payload: .listServiceEvents(.init()))
        let firstRuntime = DaemonServiceRuntime(baseRoot: root)
        await firstRuntime.disableSensitiveReadAuthorizationForTesting()
        let first = await firstRuntime.handle(request, client: client)
        guard case .success(.serviceEventsListed(let firstPage)) = first.result else {
            Issue.record("Expected a successful service-event page")
            return
        }
        #expect(firstPage.events == [event])

        let secondRequest = DaemonXPCRequest(payload: .listServiceEvents(.init()))
        let secondRuntime = DaemonServiceRuntime(baseRoot: root)
        await secondRuntime.disableSensitiveReadAuthorizationForTesting()
        let second = await secondRuntime.handle(secondRequest, client: client)
        guard case .success(.serviceEventsListed(let secondPage)) = second.result else {
            Issue.record("Expected a durable service-event page after restart")
            return
        }
        #expect(secondPage == firstPage)
        try second.validate(for: secondRequest)
    }

    @Test("malformed and unknown payload cases fail decoding")
    func malformedPayload() {
        let malformed = Data(#"{"protocolVersion":2,"commandID":"11111111-2222-3333-4444-555555555555","correlationID":"AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE","issuedAt":0,"deadline":1,"payload":{"unknownOperation":{}}}"#.utf8)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(DaemonXPCRequest.self, from: malformed)
        }
    }

    @Test("start and heartbeat payloads enforce transport-level constraints")
    func transportValidationForStartAndHeartbeat() throws {
        let now = Date()
        let baseInterface = String(repeating: "a", count: 32)
        let oversizedInterface = String(repeating: "a", count: 33)
        let boundary = DaemonXPCRequest(
            issuedAt: now,
            payload: .start(.init(interfaceName: baseInterface, address: "192.168.1.10", httpPort: 8080, proxyModeOnly: true))
        )
        try boundary.validate()

        let capture = DaemonQualificationCapturePayload(
            imageID: UUID(),
            firmware: .legacyBIOS,
            durationSeconds: 5
        )
        let captureRequest = DaemonXPCRequest(
            issuedAt: now,
            payload: .start(.init(
                interfaceName: baseInterface,
                address: "192.168.1.10",
                qualificationCapture: capture
            ))
        )
        try captureRequest.validate()
        let encodedCapture = try JSONEncoder().encode(captureRequest)
        #expect(try JSONDecoder().decode(DaemonXPCRequest.self, from: encodedCapture) == captureRequest)

        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .start(.init(
                    interfaceName: baseInterface,
                    address: "192.168.1.10",
                    qualificationCapture: .init(
                        imageID: PXECoreContractIdentifiers.zeroUUID,
                        firmware: .legacyBIOS
                    )
                ))
            ).validate()
        }
        for duration in [4, 14401] {
            #expect(throws: ServiceError.self) {
                try DaemonXPCRequest(
                    issuedAt: now,
                    payload: .start(.init(
                        interfaceName: baseInterface,
                        address: "192.168.1.10",
                        qualificationCapture: .init(
                            imageID: UUID(),
                            firmware: .uefiX64,
                            durationSeconds: duration
                        )
                    ))
                ).validate()
            }
        }

        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .start(.init(interfaceName: "bad interface", address: "192.168.1.10"))
            ).validate()
        }
        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .start(.init(interfaceName: oversizedInterface, address: "192.168.1.10"))
            ).validate()
        }
        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .start(.init(interfaceName: baseInterface, address: "999.999.999.999", httpPort: 8080))
            ).validate()
        }
        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .start(.init(interfaceName: baseInterface, address: "192.168.1.10", httpPort: 0, proxyModeOnly: true))
            ).validate()
        }
        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .start(.init(interfaceName: baseInterface, address: "192.168.1.10", httpPort: 8080, proxyModeOnly: false))
            ).validate()
        }

        try DaemonXPCRequest(
            issuedAt: now,
            payload: .heartbeat(.init(processIdentifier: 4_242))
        ).validate()
        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .heartbeat(.init(processIdentifier: 0))
            ).validate()
        }
        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .heartbeat(.init(processIdentifier: -1))
            ).validate()
        }
    }

    @Test("stop payload boundary checks stay transport-safe")
    func stopPayloadBounds() throws {
        let now = Date()
        let validStop = DaemonXPCRequest(
            issuedAt: now,
            payload: .stop(.init(reason: "maintenance", gracePeriod: 10))
        )
        try validStop.validate()

        let oversizedReason = DaemonXPCRequest(
            issuedAt: now,
            payload: .stop(.init(reason: String(repeating: "x", count: 1_000), gracePeriod: 1))
        )
        #expect(throws: ServiceError.self) { try oversizedReason.validate() }
        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .stop(.init(reason: "invalid", gracePeriod: 31))
            ).validate()
        }
    }

    @Test("import and diagnostics payloads enforce filename, interface, and port boundaries")
    func importAndDiagnosticTransportValidation() throws {
        let now = Date()
        let validImport = DaemonXPCRequest(
            issuedAt: now,
            payload: .importImage(.init(
                originalFilename: "en-us_windows_11.iso",
                preferredDisplayName: String(repeating: "x", count: 120)
            ))
        )
        try validImport.validate()
        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .importImage(.init(originalFilename: "../outside.iso"))
            ).validate()
        }
        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .importImage(.init(
                    originalFilename: String(repeating: "x", count: 256) + ".iso"
                ))
            ).validate()
        }
        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .importImage(.init(
                    originalFilename: "not-an-iso.txt",
                    preferredDisplayName: String(repeating: "x", count: 121)
                ))
            ).validate()
        }
        let validDiagnostic = DaemonXPCRequest(
            issuedAt: now,
            payload: .diagnostics(.init(selectedInterface: "en0", address: "10.0.0.10", httpPort: 8_080))
        )
        try validDiagnostic.validate()
        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .diagnostics(.init(selectedInterface: "bad interface", address: "10.0.0.10", httpPort: 8_080))
            ).validate()
        }
        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .diagnostics(.init(selectedInterface: "en0", address: "bad-address", httpPort: 8_080))
            ).validate()
        }
        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .diagnostics(.init(selectedInterface: "en0", address: "10.0.0.10", httpPort: 0))
            ).validate()
        }
    }

    @Test("diagnostics payload fuzz rejects non-ASCII, delimiter, and overflow interfaces")
    func diagnosticInterfaceFuzzValidation() throws {
        let now = Date()
        let validShort = DaemonXPCRequest(
            issuedAt: now,
            payload: .diagnostics(.init(
                selectedInterface: "e0-n0_0.a",
                address: "10.0.0.10",
                httpPort: 8_080
            ))
        )
        try validShort.validate()

        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .diagnostics(.init(
                    selectedInterface: "",
                    address: "10.0.0.10",
                    httpPort: 8_080
                ))
            ).validate()
        }
        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .diagnostics(.init(
                    selectedInterface: "a very.long.interface.name.with+weird|chars",
                    address: "10.0.0.10",
                    httpPort: 8_080
                ))
            ).validate()
        }
        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .diagnostics(.init(
                    selectedInterface: "eth0😈",
                    address: "10.0.0.10",
                    httpPort: 8_080
                ))
            ).validate()
        }

        let maxLength = String(repeating: "a", count: 32)
        let overflow = String(repeating: "a", count: 33)
        let validMaxLength = DaemonXPCRequest(
            issuedAt: now,
            payload: .diagnostics(.init(
                selectedInterface: maxLength,
                address: "10.0.0.10",
                httpPort: 8_080
            ))
        )
        try validMaxLength.validate()
        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .diagnostics(.init(
                    selectedInterface: overflow,
                    address: "10.0.0.10",
                    httpPort: 8_080
                ))
            ).validate()
        }
    }

    @Test("recipe-pack and download requests enforce bounded identifiers, revisions, and action constraints")
    func recipePackAndDownloadTransportValidation() throws {
        let now = Date()
        let version = try #require(SemanticVersion("1.0.0"))
        let maxVersion = try #require(SemanticVersion("255.255.255"))
        let validPack = RecipePackArchive(
            canonicalManifest: Data("{}".utf8),
            manifestSHA256: String(repeating: "0", count: 64),
            signatureAlgorithm: .ed25519,
            keyID: "recipe-test-key",
            signature: Data(repeating: 0x11, count: 64)
        )
        let maxLengthPackID = String(repeating: "x", count: 255)
        let overflowRevision = UInt64(Int64.max) + 1

        let oversizedManifest = RecipePackArchive(
            canonicalManifest: Data(repeating: 0x41, count: RecipePackVerifier.maximumManifestBytes + 1),
            manifestSHA256: String(repeating: "a", count: 64),
            signatureAlgorithm: .ed25519,
            keyID: "recipe-test-key",
            signature: Data(repeating: 0x22, count: 64)
        )
        #expect(throws: RecipePackError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .installRecipePack(.init(
                    archive: oversizedManifest,
                    expectedRevision: 1
                ))
            ).validate()
        }

        #expect(throws: RecipePackError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .activateRecipePack(.init(packID: "", version: version, expectedRevision: 1))
            ).validate()
        }
        #expect(throws: RecipePackError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .installRecipePack(.init(archive: validPack, expectedRevision: overflowRevision))
            ).validate()
        }
        #expect(throws: RecipePackError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .removeRecipePack(.init(packID: maxLengthPackID + "x", version: version, expectedRevision: 1))
            ).validate()
        }
        #expect(throws: RecipePackError.self) {
            try DaemonXPCRequest(
                payload: .rollbackRecipePack(.init(expectedRevision: overflowRevision))
            ).validate()
        }
        try DaemonXPCRequest(
            issuedAt: now,
            payload: .rollbackRecipePack(.init(expectedRevision: 0)),
            ).validate()

        #expect(throws: DownloadProviderError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .createDownloadJob(.init(
                    providerID: "invalid/id",
                    providerVersion: maxVersion,
                    artifactID: "ubuntu-24.04.4-desktop-amd64",
                    automaticallyImport: false,
                    expectedRevision: 1
                ))
            ).validate()
        }
        #expect(throws: DownloadProviderError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .createDownloadJob(.init(
                    providerID: "org.example.provider",
                    providerVersion: maxVersion,
                    artifactID: "bad/ artifact",
                    destinationMode: .downloadOnly,
                    automaticallyImport: true,
                    expectedRevision: 1
                ))
            ).validate()
        }
        #expect(throws: DownloadProviderError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .createDownloadJob(.init(
                    providerID: "org.example.provider",
                    providerVersion: maxVersion,
                    artifactID: "ubuntu-24.04.4-desktop-amd64",
                    automaticallyImport: true,
                    expectedRevision: overflowRevision
                ))
            ).validate()
        }
        #expect(throws: DownloadProviderError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .createDownloadJob(.init(
                    providerID: "org.example.provider",
                    providerVersion: maxVersion,
                    artifactID: "ubuntu-24.04.4-desktop-amd64",
                    destinationMode: .downloadOnly,
                    automaticallyImport: true,
                    expectedRevision: 1
                ))
            ).validate()
        }
        try DaemonXPCRequest(
            issuedAt: now,
            payload: .createDownloadJob(.init(
                providerID: "org.example.provider",
                providerVersion: maxVersion,
                artifactID: "ubuntu-24.04.4-desktop-amd64",
                destinationMode: .downloadOnly,
                automaticallyImport: false,
                expectedRevision: 1
            ))
        ).validate()

        #expect(throws: DownloadProviderError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .controlDownloadJob(.init(
                    jobID: UUID(),
                    action: .pause,
                    keepReusablePartial: true,
                    expectedRevision: 1
                ))
            ).validate()
        }
        try DaemonXPCRequest(
            issuedAt: now,
            payload: .controlDownloadJob(.init(
                jobID: UUID(),
                action: .pause,
                keepReusablePartial: false,
                expectedRevision: 1
            ))
        ).validate()
    }

    @Test("bulk metadata transport validates target-mode consistency and response ordering")
    func bulkMetadataTransportValidation() throws {
        let now = Date()
        let images = (0..<ImageMetadataBulkRequest.maximumTargets).map { _ in UUID() }
        let imagesPlusOne = images + [UUID()]
        let categories = (0..<3).map { _ in UUID() }
        let tags = (0..<3).map { _ in UUID() }

        #expect(throws: LibrarySourceContractError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .bulkMutateImageMetadata(.init(
                    imageIDs: images,
                    categoryMode: .add,
                    categoryIDs: nil,
                    tagMode: .replace,
                    tagIDs: tags
                ))
            ).validate()
        }

        #expect(throws: LibrarySourceContractError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .bulkMutateImageMetadata(.init(
                    imageIDs: imagesPlusOne,
                    categoryMode: .add,
                    categoryIDs: categories,
                    tagMode: .replace,
                    tagIDs: tags
                ))
            ).validate()
        }

        #expect(throws: LibrarySourceContractError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .bulkMutateImageMetadata(.init(
                    imageIDs: [images[0], images[0]],
                    categoryMode: .add,
                    categoryIDs: categories,
                    tagMode: .replace,
                    tagIDs: tags
                ))
            ).validate()
        }

        #expect(throws: LibrarySourceContractError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .bulkMutateImageMetadata(.init(
                    imageIDs: [],
                    categoryMode: .add,
                    categoryIDs: categories
                ))
            ).validate()
        }

        #expect(throws: LibrarySourceContractError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .bulkMutateImageMetadata(.init(
                    imageIDs: Array(images.suffix(2)),
                    categoryMode: nil,
                    categoryIDs: nil,
                    tagMode: nil,
                    tagIDs: nil
                ))
            ).validate()
        }

        let request = DaemonXPCRequest(
            issuedAt: now,
            payload: .bulkMutateImageMetadata(.init(
                imageIDs: images.suffix(3).map { $0 },
                categoryMode: .add,
                categoryIDs: categories,
                tagMode: .replace,
                tagIDs: tags
            ))
        )
        try request.validate()
        guard case .bulkMutateImageMetadata(let bulkRequest) = request.payload else { return }

        let outcomes: [ImageMetadataBulkTargetResult] = [
            ImageMetadataBulkTargetResult(
                imageID: bulkRequest.imageIDs[0],
                status: .succeeded,
                categoryCount: 2,
                tagCount: 3
            ),
            ImageMetadataBulkTargetResult(
                imageID: bulkRequest.imageIDs[1],
                status: .failed,
                categoryCount: 0,
                tagCount: 2
            ),
            ImageMetadataBulkTargetResult(
                imageID: bulkRequest.imageIDs[2],
                status: .succeeded,
                categoryCount: 1,
                tagCount: 0
            ),
        ]
        let result = ImageMetadataBulkResult(
            commandID: request.commandID,
            catalogRevision: 12,
            outcomes: outcomes
        )
        let response = DaemonXPCResponse.success(for: request, payload: .imageMetadataBulkMutated(result))
        try response.validate(for: request)

        let reordered = ImageMetadataBulkResult(
            commandID: request.commandID,
            catalogRevision: 12,
            outcomes: Array(outcomes.reversed())
        )
        #expect(throws: LibrarySourceContractError.self) {
            try DaemonXPCResponse.success(
                for: request,
                payload: .imageMetadataBulkMutated(reordered)
            ).validate(for: request)
        }

        var tooLargeCountResult = result
        tooLargeCountResult.outcomes[0].tagCount = ImageMetadataBulkRequest.maximumMemberships + 1
        #expect(throws: LibrarySourceContractError.self) {
            try DaemonXPCResponse.success(
                for: request,
                payload: .imageMetadataBulkMutated(tooLargeCountResult)
            ).validate(for: request)
        }
    }

    @Test("image-removal transport payloads validate preflight targets and typed response consistency")
    func imageRemovalTransportValidation() throws {
        let now = Date()
        let imageID = UUID()
        let validPreflightRequest = DaemonXPCRequest(
            issuedAt: now,
            payload: .preflightImageRemoval(.init(
                imageID: imageID,
                targets: [.catalogRecord, .managedISOCopy]
            ))
        )
        try validPreflightRequest.validate()

        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .preflightImageRemoval(.init(imageID: imageID, targets: []))
            ).validate()
        }

        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .preflightImageRemoval(.init(
                    imageID: imageID,
                    targets: [.catalogRecord, .catalogRecord]
                ))
            ).validate()
        }

        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .preflightImageRemoval(.init(
                    imageID: imageID,
                    targets: Array(repeating: .managedISOCopy, count: 33)
                ))
            ).validate()
        }

        let validExecuteRequest = DaemonXPCRequest(
            issuedAt: now,
            payload: .removeImage(.init(confirmationToken: UUID()))
        )
        let commandID = validExecuteRequest.commandID
        let validRemovalResult = ImageRemovalResponse(
            commandID: commandID,
            auditResult: ImageRemovalAuditResult(
                operationID: commandID,
                imageID: imageID,
                removedTargets: [],
                catalogRevision: 4,
                cleanupPending: false,
                message: "Image removal committed."
            )
        )
        let validRemovalResponse = DaemonXPCResponse.success(
            for: validExecuteRequest,
            payload: .imageRemoved(validRemovalResult)
        )
        try validRemovalResponse.validate(for: validExecuteRequest)

        #expect(throws: ServiceError.self) {
            try DaemonXPCRequest(
                issuedAt: now,
                payload: .removeImage(.init(confirmationToken: UUID(uuidString: "00000000-0000-0000-0000-000000000000")!))
            ).validate()
        }

        let badPreflightResponse = DaemonXPCResponse.success(
            for: validPreflightRequest,
            payload: .imageRemovalPrepared(
                ImageRemovalPreflightResponse(
                    commandID: validPreflightRequest.commandID,
                    preflight: ImageRemovalPreflight(
                        imageID: UUID(),
                        catalogRevision: 1,
                        resolvedTargets: [],
                        blockers: ["blocked"]
                    )
                )
            )
        )
        #expect(throws: ServiceError.self) {
            try badPreflightResponse.validate(for: validPreflightRequest)
        }

        let badRemovalResult = ImageRemovalResponse(
            commandID: commandID,
            auditResult: ImageRemovalAuditResult(
                operationID: UUID(),
                imageID: imageID,
                removedTargets: [],
                catalogRevision: 4,
                cleanupPending: false,
                message: "Image removal committed."
            )
        )
        let badRemovalResponse = DaemonXPCResponse.success(
            for: validExecuteRequest,
            payload: .imageRemoved(badRemovalResult)
        )
        #expect(throws: ServiceError.self) {
            try badRemovalResponse.validate(for: validExecuteRequest)
        }
    }

    @Test("selective managed-copy preflight is exact-scope and consequence bound")
    func selectiveManagedCopyRemovalTransportValidation() throws {
        let now = Date()
        let imageID = UUID(uuidString: "6B100000-0000-0000-0000-000000000001")!
        let primaryID = UUID(uuidString: "6B100000-0000-0000-0000-000000000002")!
        let affectedID = UUID(uuidString: "6B100000-0000-0000-0000-000000000003")!
        let primary = ImageLocationDisclosure(
            id: primaryID,
            canonicalImageID: imageID,
            ownership: .managed,
            storedFilename: "primary.iso",
            availability: .available,
            isPrimary: true,
            createdAt: now
        )
        let affected = ImageLocationDisclosure(
            id: affectedID,
            canonicalImageID: imageID,
            ownership: .managed,
            storedFilename: "secondary.iso",
            availability: .available,
            isPrimary: false,
            createdAt: now
        )
        let consequence = ManagedCopyRemovalConsequence(
            canonicalDisplayName: "Ubuntu 24.04 LTS",
            affectedLocation: affected,
            remainingLocations: [primary],
            reclaimedByteCount: 8_589_934_592
        )
        let request = DaemonXPCRequest(
            issuedAt: now,
            payload: .preflightImageRemoval(.init(
                imageID: imageID,
                targets: [.managedImageLocation(affectedID)]
            ))
        )
        try request.validate(at: now)

        let decodedRequest = try JSONDecoder().decode(
            DaemonXPCRequest.self,
            from: JSONEncoder().encode(request)
        )
        #expect(decodedRequest == request)

        let preflight = ImageRemovalPreflight(
            imageID: imageID,
            catalogRevision: 22,
            resolvedTargets: [.init(
                target: .managedImageLocation(affectedID),
                ownership: .pxeStudioManaged,
                exactPath: "/Library/Images/secondary.iso",
                exists: true
            )],
            blockers: [],
            managedCopyConsequence: consequence,
            confirmationToken: UUID(),
            expiresAt: now.addingTimeInterval(60)
        )
        let validResponse = DaemonXPCResponse.success(
            for: request,
            payload: .imageRemovalPrepared(.init(
                commandID: request.commandID,
                preflight: preflight
            )),
            completedAt: now.addingTimeInterval(1)
        )
        try validResponse.validate(for: request)

        let blockedPreflight = ImageRemovalPreflight(
            imageID: imageID,
            catalogRevision: 22,
            resolvedTargets: [.init(
                target: .managedImageLocation(affectedID),
                ownership: .pxeStudioManaged,
                exactPath: "/Library/Images/secondary.iso",
                exists: false
            )],
            blockers: ["The selected managed copy is missing."]
        )
        try DaemonXPCResponse.success(
            for: request,
            payload: .imageRemovalPrepared(.init(
                commandID: request.commandID,
                preflight: blockedPreflight
            )),
            completedAt: now.addingTimeInterval(1)
        ).validate(for: request)

        let invalidTargetSets: [[ImageRemovalTarget]] = [
            [.managedISOCopy, .managedImageLocation(affectedID)],
            [.catalogRecord, .managedImageLocation(affectedID)],
            [.extractedAssets, .managedImageLocation(affectedID)],
            [.sourceLocation(UUID()), .managedImageLocation(affectedID)],
            [.userOwnedReferencedFile(UUID()), .managedImageLocation(affectedID)],
            [.managedImageLocation(affectedID), .managedImageLocation(UUID())],
        ]
        for targets in invalidTargetSets {
            #expect(throws: ServiceError.self) {
                try DaemonXPCRequest(
                    issuedAt: now,
                    payload: .preflightImageRemoval(.init(imageID: imageID, targets: targets))
                ).validate(at: now)
            }
        }

        var missingConsequence = preflight
        missingConsequence.managedCopyConsequence = nil
        #expect(throws: ServiceError.self) {
            try DaemonXPCResponse.success(
                for: request,
                payload: .imageRemovalPrepared(.init(
                    commandID: request.commandID,
                    preflight: missingConsequence
                )),
                completedAt: now.addingTimeInterval(1)
            ).validate(for: request)
        }

        var blockedWithConsequence = blockedPreflight
        blockedWithConsequence.managedCopyConsequence = consequence
        #expect(throws: ServiceError.self) {
            try DaemonXPCResponse.success(
                for: request,
                payload: .imageRemovalPrepared(.init(
                    commandID: request.commandID,
                    preflight: blockedWithConsequence
                )),
                completedAt: now.addingTimeInterval(1)
            ).validate(for: request)
        }

        var wrongResolvedTarget = preflight
        wrongResolvedTarget.resolvedTargets[0].target = .managedImageLocation(UUID())
        #expect(throws: ServiceError.self) {
            try DaemonXPCResponse.success(
                for: request,
                payload: .imageRemovalPrepared(.init(
                    commandID: request.commandID,
                    preflight: wrongResolvedTarget
                )),
                completedAt: now.addingTimeInterval(1)
            ).validate(for: request)
        }

        var extraResolvedTarget = preflight
        extraResolvedTarget.resolvedTargets.append(.init(
            target: .extractedAssets,
            ownership: .pxeStudioManaged,
            exactPath: "/Library/Assets/extra",
            exists: true
        ))
        #expect(throws: ServiceError.self) {
            try DaemonXPCResponse.success(
                for: request,
                payload: .imageRemovalPrepared(.init(
                    commandID: request.commandID,
                    preflight: extraResolvedTarget
                )),
                completedAt: now.addingTimeInterval(1)
            ).validate(for: request)
        }

        var wrongAffectedLocation = preflight
        wrongAffectedLocation.managedCopyConsequence?.affectedLocation.id = UUID()
        #expect(throws: ServiceError.self) {
            try DaemonXPCResponse.success(
                for: request,
                payload: .imageRemovalPrepared(.init(
                    commandID: request.commandID,
                    preflight: wrongAffectedLocation
                )),
                completedAt: now.addingTimeInterval(1)
            ).validate(for: request)
        }

        let aggregateRequest = DaemonXPCRequest(
            issuedAt: now,
            payload: .preflightImageRemoval(.init(
                imageID: imageID,
                targets: [.managedISOCopy]
            ))
        )
        #expect(throws: ServiceError.self) {
            try DaemonXPCResponse.success(
                for: aggregateRequest,
                payload: .imageRemovalPrepared(.init(
                    commandID: aggregateRequest.commandID,
                    preflight: preflight
                )),
                completedAt: now.addingTimeInterval(1)
            ).validate(for: aggregateRequest)
        }
    }

    @Test("version and bounded deadline validation fail closed")
    func versionAndDeadlineValidation() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let payload = DaemonXPCRequestPayload.snapshot(.init())

        #expect(BackendCapabilities.protocolVersion == 23)

        let priorVersion = DaemonXPCRequest(
            protocolVersion: 18,
            issuedAt: now,
            deadline: now.addingTimeInterval(10),
            payload: payload
        )
        #expect(throws: DaemonXPCContractError.unsupportedVersion(18)) {
            try priorVersion.validate(at: now)
        }

        let wrongVersion = DaemonXPCRequest(
            protocolVersion: 1,
            issuedAt: now,
            deadline: now.addingTimeInterval(10),
            payload: payload
        )
        #expect(throws: DaemonXPCContractError.unsupportedVersion(1)) {
            try wrongVersion.validate(at: now)
        }

        let expired = DaemonXPCRequest(
            issuedAt: now.addingTimeInterval(-20),
            deadline: now.addingTimeInterval(-1),
            payload: payload
        )
        #expect(throws: DaemonXPCContractError.deadlineExceeded) {
            try expired.validate(at: now)
        }

        let unbounded = DaemonXPCRequest(
            issuedAt: now,
            deadline: now.addingTimeInterval(DaemonXPCRequest.maximumDeadlineHorizon + 1),
            payload: payload
        )
        #expect(throws: DaemonXPCContractError.invalidDeadline) {
            try unbounded.validate(at: now)
        }

        let forgedFutureIssueDate = DaemonXPCRequest(
            issuedAt: now.addingTimeInterval(DaemonXPCRequest.maximumDeadlineHorizon * 2),
            deadline: now.addingTimeInterval(DaemonXPCRequest.maximumDeadlineHorizon * 2 + 30),
            payload: payload
        )
        #expect(throws: DaemonXPCContractError.invalidDeadline) {
            try forgedFutureIssueDate.validate(at: now)
        }
    }

    @Test("response protocol versions are validated against the request")
    func responseProtocolVersionMismatchValidation() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let request = DaemonXPCRequest(
            issuedAt: now,
            payload: .snapshot(.init())
        )
        var response = DaemonXPCResponse.success(
            for: request,
            payload: .snapshot(ServiceSnapshot())
        )
        response.protocolVersion = 1

        #expect(throws: DaemonXPCContractError.unsupportedVersion(1)) {
            try response.validate(for: request)
        }
    }

    @Test("response validation enforces correlation, command, kind, and completion deadline")
    func responseValidation() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let request = DaemonXPCRequest(
            issuedAt: now,
            deadline: now.addingTimeInterval(10),
            payload: .snapshot(.init())
        )
        let valid = DaemonXPCResponse.success(
            for: request,
            payload: .snapshot(ServiceSnapshot()),
            completedAt: now.addingTimeInterval(1)
        )
        try valid.validate(for: request)

        var wrongCorrelation = valid
        wrongCorrelation.correlationID = UUID()
        #expect(throws: DaemonXPCContractError.correlationMismatch) {
            try wrongCorrelation.validate(for: request)
        }

        var wrongKind = valid
        wrongKind.kind = .heartbeat
        #expect(throws: DaemonXPCContractError.kindMismatch) {
            try wrongKind.validate(for: request)
        }

        var late = valid
        late.completedAt = request.deadline.addingTimeInterval(0.001)
        #expect(throws: DaemonXPCContractError.deadlineExceeded) {
            try late.validate(for: request)
        }
    }

    @Test("structured failures preserve retry and details")
    func structuredFailure() throws {
        let request = DaemonXPCRequest(payload: .snapshot(.init()))
        let failure = ServiceErrorDTO(
            code: "busy",
            message: "Try later",
            recoverySuggestion: "Retry the request.",
            retryAfterMilliseconds: 250,
            details: ["queue": "control"]
        )
        let envelope = DaemonXPCResponse.failure(for: request, error: failure)
        let decoded = try JSONDecoder().decode(
            DaemonXPCResponse.self,
            from: JSONEncoder().encode(envelope)
        )

        #expect(decoded.failure == failure)
        #expect(decoded.failure?.retryAfterMilliseconds == 250)
        #expect(decoded.failure?.details == ["queue": "control"])
        #expect(throws: ServiceErrorDTO.self) {
            try decoded.successPayload(for: request)
        }
    }

    @Test("expired requests are rejected before runtime dispatch")
    func runtimeDeadlineRejection() async {
        let now = Date()
        let request = DaemonXPCRequest(
            issuedAt: now.addingTimeInterval(-10),
            deadline: now.addingTimeInterval(-1),
            payload: .snapshot(.init())
        )
        let runtime = DaemonServiceRuntime(baseRoot: URL(fileURLWithPath: "/nonexistent/pxe-xpc-deadline"))
        let response = await runtime.handle(
            request,
            client: DaemonXPCClientIdentity(processIdentifier: 77, effectiveUserIdentifier: 501)
        )

        #expect(response.failure?.code == "deadlineExceeded")
    }

    @Test("duplicate command responses are re-correlated to the retry envelope")
    func duplicateRecorrelation() async throws {
        let now = Date()
        let commandID = UUID()
        let firstRequest = DaemonXPCRequest(
            commandID: commandID,
            correlationID: UUID(),
            issuedAt: now,
            deadline: now.addingTimeInterval(30),
            payload: .snapshot(.init())
        )
        let retryRequest = DaemonXPCRequest(
            commandID: commandID,
            correlationID: UUID(),
            issuedAt: now,
            deadline: now.addingTimeInterval(30),
            payload: .snapshot(.init())
        )
        let runtime = DaemonServiceRuntime(baseRoot: URL(fileURLWithPath: "/nonexistent/pxe-xpc-duplicate"))
        let client = DaemonXPCClientIdentity(processIdentifier: 78, effectiveUserIdentifier: 501)

        let first = await runtime.handle(firstRequest, client: client)
        let retry = await runtime.handle(retryRequest, client: client)

        #expect(first.correlationID == firstRequest.correlationID)
        #expect(retry.correlationID == retryRequest.correlationID)
        #expect(first.result == retry.result)
        try retry.validate(for: retryRequest)
    }

    @Test("reply gate permits exactly one callback under a race")
    func oneShotReplyGate() {
        let counter = ReplyCounter()
        let gate = XPCReplyBox { _, _ in counter.increment() }

        DispatchQueue.concurrentPerform(iterations: 128) { _ in
            gate.call(Data(), nil)
        }

        #expect(counter.value == 1)
    }

    @Test("concurrent live correlation duplicates are rejected and the owner drains")
    func liveCorrelationReservationIsExclusiveAndDrainable() async throws {
        let handlerStarted = SuspendedTaskGate()
        let handlerCalls = ReplyCounter()
        let admissionController = XPCWorkAdmissionController()
        let identity = DaemonXPCClientIdentity(
            processIdentifier: 91,
            effectiveUserIdentifier: 501,
            connectionGeneration: UUID(uuidString: "C2000000-0000-0000-0000-000000000001")!
        )
        let service = DaemonXPCExportedService(
            identity: identity,
            admissionController: admissionController,
            handler: { request, _ in
                handlerCalls.increment()
                handlerStarted.release()
                while !Task.isCancelled { await Task.yield() }
                return .failure(
                    for: request,
                    error: ServiceErrorDTO(
                        code: "handlerCancelled",
                        message: "The test handler observed connection invalidation."
                    )
                )
            },
            importHandler: { request, _, _ in
                .failure(
                    for: request,
                    error: ServiceErrorDTO(
                        code: "unexpectedImport",
                        message: "Unexpected import route."
                    )
                )
            }
        )
        defer { service.invalidate() }
        let request = DaemonXPCRequest(
            commandID: UUID(uuidString: "C2000000-0000-0000-0000-000000000002")!,
            correlationID: UUID(uuidString: "C2000000-0000-0000-0000-000000000003")!,
            payload: .snapshot(.init())
        )

        let ownerReply = Task { try await sendRequest(request, to: service) }
        await handlerStarted.wait()
        let duplicateReplies = try await withThrowingTaskGroup(
            of: DaemonXPCResponse.self,
            returning: [DaemonXPCResponse].self
        ) { group in
            for _ in 0..<4 {
                group.addTask { try await sendRequest(request, to: service) }
            }
            var responses: [DaemonXPCResponse] = []
            for try await response in group { responses.append(response) }
            return responses
        }

        #expect(duplicateReplies.count == 4)
        for response in duplicateReplies {
            #expect(response.failure?.code == "duplicateCorrelationID")
            try response.validate(for: request)
        }
        #expect(handlerCalls.value == 1)
        #expect(admissionController.snapshot().total == 1)

        service.prepareForListenerShutdown()
        #expect(await service.drainInvalidatedTasks(timeout: 2))
        let ownerResponse = try await ownerReply.value
        #expect(ownerResponse.failure?.code == "handlerCancelled")
        #expect(handlerCalls.value == 1)
        #expect(admissionController.snapshot().total == 0)
    }

    @Test("stale completion cannot remove a reused correlation reservation")
    func taskCompletionIsReservationTokenBound() throws {
        let registry = XPCConnectionTaskRegistry()
        let correlationID = UUID()
        let first = try requireReservation(for: correlationID, in: registry)
        registry.complete(first)
        let second = try requireReservation(for: correlationID, in: registry)

        registry.complete(first)
        #expect(registry.activeTaskCount == 1)
        registry.complete(second)
        #expect(registry.activeTaskCount == 0)
    }

    @Test("request cancellation works before and after task registration")
    func cancellationRegistry() async throws {
        let registry = XPCConnectionTaskRegistry()
        let firstID = UUID()
        let firstReservation = try requireReservation(for: firstID, in: registry)
        let first = Task<Void, Never> {
            while !Task.isCancelled { await Task.yield() }
        }
        registry.register(first, for: firstReservation)
        registry.cancel(firstID)
        await first.value
        #expect(first.isCancelled)
        registry.complete(firstReservation)

        let secondID = UUID()
        registry.cancel(secondID)
        let secondReservation = try requireReservation(for: secondID, in: registry)
        let second = Task<Void, Never> {
            while !Task.isCancelled { await Task.yield() }
        }
        registry.register(second, for: secondReservation)
        await second.value
        #expect(second.isCancelled)
        registry.complete(secondReservation)
        #expect(registry.activeTaskCount == 0)
    }

    @Test("connection invalidation detaches a task that never returns by the drain deadline")
    func boundedInvalidationDrain() async throws {
        let registry = XPCConnectionTaskRegistry()
        let gate = SuspendedTaskGate()
        let task = Task<Void, Never> { await gate.wait() }
        let reservation = try requireReservation(for: UUID(), in: registry)
        registry.register(task, for: reservation)

        let clock = ContinuousClock()
        let started = clock.now
        let fullyDrained = await registry.invalidateAndDrain(timeout: 0.05)
        let elapsed = started.duration(to: clock.now)

        #expect(!fullyDrained)
        #expect(registry.activeTaskCount == 0)
        // The implementation deadline is 50 ms. Keep a generous wall-clock
        // ceiling because this suite intentionally saturates the cooperative
        // executor when all service tests run in parallel.
        #expect(elapsed < .seconds(10))
        #expect(task.isCancelled)

        // Let the synthetic non-cooperative task finish so the test itself
        // leaves no suspended work behind.
        gate.release()
        await task.value
    }

    @Test("client identity distinguishes accepted connections from the same process")
    func clientIdentityIncludesConnectionGeneration() {
        let firstGeneration = UUID(uuidString: "C1000000-0000-0000-0000-000000000001")!
        let secondGeneration = UUID(uuidString: "C1000000-0000-0000-0000-000000000002")!
        let first = DaemonXPCClientIdentity(
            processIdentifier: 4_242,
            effectiveUserIdentifier: 501,
            connectionGeneration: firstGeneration
        )
        let second = DaemonXPCClientIdentity(
            processIdentifier: first.processIdentifier,
            effectiveUserIdentifier: first.effectiveUserIdentifier,
            connectionGeneration: secondGeneration
        )

        #expect(first != second)
        #expect(first.connectionGeneration == firstGeneration)
        #expect(second.connectionGeneration == secondGeneration)
    }

    @Test("accepted connection generation reaches request, import, and invalidation callbacks")
    func acceptedConnectionGenerationIsPreserved() async throws {
        let generation = UUID(uuidString: "C1000000-0000-0000-0000-000000000011")!
        let generations = ConnectionGenerationSource([generation])
        let requestIdentities = ClientIdentityRecorder()
        let importIdentities = ClientIdentityRecorder()
        let invalidatedIdentities = ClientIdentityRecorder()
        let anonymousListener = NSXPCListener.anonymous()
        let listener = PXEDaemonXPCListener(
            listener: anonymousListener,
            clientRequirement: "true",
            onConnectionInvalidated: invalidatedIdentities.record,
            connectionGenerationProvider: generations.next,
            handler: { request, identity in
                requestIdentities.record(identity)
                return .failure(
                    for: request,
                    error: ServiceErrorDTO(code: "identityCaptured", message: "Identity captured")
                )
            },
            importHandler: { request, _, identity in
                importIdentities.record(identity)
                return .failure(
                    for: request,
                    error: ServiceErrorDTO(code: "identityCaptured", message: "Identity captured")
                )
            }
        )
        listener.resume()
        defer { listener.invalidate() }

        let client = makeAnonymousXPCClient(endpoint: anonymousListener.endpoint)
        defer { client.invalidate() }
        try await sendRequest(
            DaemonXPCRequest(payload: .snapshot(.init())),
            over: client
        )
        try await sendImportRequest(
            DaemonXPCRequest(payload: .importImage(.init(originalFilename: "identity.iso"))),
            over: client
        )

        let expected = DaemonXPCClientIdentity(
            processIdentifier: getpid(),
            effectiveUserIdentifier: geteuid(),
            connectionGeneration: generation
        )
        #expect(requestIdentities.snapshot == [expected])
        #expect(importIdentities.snapshot == [expected])

        client.invalidate()
        let invalidations = await invalidatedIdentities.waitForCount(1)
        #expect(invalidations == [expected])
    }

    @Test("a duplicate generated identity cannot evict the registered connection")
    func duplicateConnectionGenerationFailsWithoutEviction() async throws {
        let generation = UUID(uuidString: "C1000000-0000-0000-0000-000000000012")!
        let generations = ConnectionGenerationSource([generation, generation])
        let requestIdentities = ClientIdentityRecorder()
        let invalidatedIdentities = ClientIdentityRecorder()
        let anonymousListener = NSXPCListener.anonymous()
        let listener = PXEDaemonXPCListener(
            listener: anonymousListener,
            clientRequirement: "true",
            onConnectionInvalidated: invalidatedIdentities.record,
            connectionGenerationProvider: generations.next,
            handler: { request, identity in
                requestIdentities.record(identity)
                return .failure(
                    for: request,
                    error: ServiceErrorDTO(code: "identityCaptured", message: "Identity captured")
                )
            },
            importHandler: { request, _, _ in
                .failure(
                    for: request,
                    error: ServiceErrorDTO(code: "unexpectedImport", message: "Unexpected import")
                )
            }
        )
        listener.resume()
        defer { listener.invalidate() }

        let registered = makeAnonymousXPCClient(endpoint: anonymousListener.endpoint)
        defer { registered.invalidate() }
        try await sendRequest(
            DaemonXPCRequest(payload: .snapshot(.init())),
            over: registered
        )

        let duplicate = NSXPCConnection(listenerEndpoint: anonymousListener.endpoint)
        duplicate.remoteObjectInterface = NSXPCInterface(
            with: PXEDaemonXPCProtocol.self
        )
        duplicate.resume()
        defer { duplicate.invalidate() }
        let duplicateRequest = DaemonXPCRequest(payload: .snapshot(.init()))
        let duplicateData = try JSONEncoder().encode(duplicateRequest)
        let duplicateProxy = try daemonProxy(for: duplicate)
        duplicateProxy.sendRequest(duplicateData) { _, _ in }
        #expect(await generations.waitForConsumptionCount(2))
        #expect(listener.activeConnectionCount == 1)
        duplicate.invalidate()

        try await sendRequest(
            DaemonXPCRequest(payload: .snapshot(.init())),
            over: registered
        )
        let expected = DaemonXPCClientIdentity(
            processIdentifier: getpid(),
            effectiveUserIdentifier: geteuid(),
            connectionGeneration: generation
        )
        #expect(requestIdentities.snapshot == [expected, expected])
        #expect(invalidatedIdentities.snapshot.isEmpty)
    }

    @Test("non-owner and owner generations invalidate independently for the same PID")
    func samePIDConnectionInvalidationIsGenerationBound() async throws {
        let ownerGeneration = UUID(uuidString: "C1000000-0000-0000-0000-000000000021")!
        let nonOwnerGeneration = UUID(uuidString: "C1000000-0000-0000-0000-000000000022")!
        let generations = ConnectionGenerationSource([ownerGeneration, nonOwnerGeneration])
        let requestIdentities = ClientIdentityRecorder()
        let invalidatedIdentities = ClientIdentityRecorder()
        let anonymousListener = NSXPCListener.anonymous()
        let listener = PXEDaemonXPCListener(
            listener: anonymousListener,
            clientRequirement: "true",
            onConnectionInvalidated: invalidatedIdentities.record,
            connectionGenerationProvider: generations.next,
            handler: { request, identity in
                requestIdentities.record(identity)
                return .failure(
                    for: request,
                    error: ServiceErrorDTO(code: "identityCaptured", message: "Identity captured")
                )
            },
            importHandler: { request, _, _ in
                .failure(
                    for: request,
                    error: ServiceErrorDTO(code: "unexpectedImport", message: "Unexpected import")
                )
            }
        )
        listener.resume()
        defer { listener.invalidate() }

        let ownerConnection = makeAnonymousXPCClient(endpoint: anonymousListener.endpoint)
        defer { ownerConnection.invalidate() }
        try await sendRequest(
            DaemonXPCRequest(payload: .snapshot(.init())),
            over: ownerConnection
        )
        let nonOwnerConnection = makeAnonymousXPCClient(endpoint: anonymousListener.endpoint)
        defer { nonOwnerConnection.invalidate() }
        try await sendRequest(
            DaemonXPCRequest(payload: .snapshot(.init())),
            over: nonOwnerConnection
        )

        let owner = DaemonXPCClientIdentity(
            processIdentifier: getpid(),
            effectiveUserIdentifier: geteuid(),
            connectionGeneration: ownerGeneration
        )
        let nonOwner = DaemonXPCClientIdentity(
            processIdentifier: owner.processIdentifier,
            effectiveUserIdentifier: owner.effectiveUserIdentifier,
            connectionGeneration: nonOwnerGeneration
        )
        #expect(requestIdentities.snapshot == [owner, nonOwner])

        nonOwnerConnection.invalidate()
        let nonOwnerInvalidation = await invalidatedIdentities.waitForCount(1)
        #expect(nonOwnerInvalidation == [nonOwner])

        try await sendRequest(
            DaemonXPCRequest(payload: .snapshot(.init())),
            over: ownerConnection
        )
        #expect(requestIdentities.snapshot == [owner, nonOwner, owner])

        ownerConnection.invalidate()
        let allInvalidations = await invalidatedIdentities.waitForCount(2)
        #expect(allInvalidations == [nonOwner, owner])
    }

    @Test("service XPC client makes repeated lifecycle calls safe")
    func serviceXPCClientLifecycleIsIdempotent() {
        let client = ServiceXPCClient(
            machServiceName: "dev.pxestudio.test.lifecycle.\(UUID().uuidString)",
            codeSigningRequirement: XPCPeerIdentityContract.impossibleRequirement(
                peerIdentifier: XPCPeerIdentityContract.helperIdentifier
            ),
            identityResolutionError: nil
        )

        client.resume()
        client.resume()
        DispatchQueue.concurrentPerform(iterations: 32) { _ in client.resume() }
        client.invalidate()
        client.invalidate()
        DispatchQueue.concurrentPerform(iterations: 32) { _ in client.invalidate() }
    }
}

private final class ReplyCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int { lock.withLock { count } }

    func increment() {
        lock.withLock { count += 1 }
    }
}

private final class SuspendedTaskGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?
    private var released = false

    func wait() async {
        await withCheckedContinuation { continuation in
            let resumeImmediately = lock.withLock { () -> Bool in
                guard !released else { return true }
                self.continuation = continuation
                return false
            }
            if resumeImmediately { continuation.resume() }
        }
    }

    func release() {
        let continuation = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            released = true
            defer { self.continuation = nil }
            return self.continuation
        }
        continuation?.resume()
    }
}

private final class ConnectionGenerationSource: @unchecked Sendable {
    private let lock = NSLock()
    private var generations: [UUID]
    private var consumptionCount = 0

    init(_ generations: [UUID]) {
        self.generations = generations
    }

    func next() -> UUID {
        lock.withLock {
            consumptionCount += 1
            guard !generations.isEmpty else {
                return PXECoreContractIdentifiers.zeroUUID
            }
            return generations.removeFirst()
        }
    }

    func waitForConsumptionCount(
        _ expectedCount: Int,
        timeout: Duration = .seconds(5)
    ) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            if lock.withLock({ consumptionCount >= expectedCount }) {
                return true
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return lock.withLock { consumptionCount >= expectedCount }
    }
}

private final class ClientIdentityRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var identities: [DaemonXPCClientIdentity] = []

    var snapshot: [DaemonXPCClientIdentity] {
        lock.withLock { identities }
    }

    func record(_ identity: DaemonXPCClientIdentity) {
        lock.withLock { identities.append(identity) }
    }

    func waitForCount(
        _ expectedCount: Int,
        timeout: Duration = .seconds(5)
    ) async -> [DaemonXPCClientIdentity] {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            let current = snapshot
            if current.count >= expectedCount {
                return current
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return snapshot
    }
}

private func makeAnonymousXPCClient(endpoint: NSXPCListenerEndpoint) -> NSXPCConnection {
    let connection = NSXPCConnection(listenerEndpoint: endpoint)
    connection.remoteObjectInterface = NSXPCInterface(with: PXEDaemonXPCProtocol.self)
    connection.resume()
    return connection
}

private func sendRequest(
    _ request: DaemonXPCRequest,
    over connection: NSXPCConnection
) async throws {
    let proxy = try daemonProxy(for: connection)
    let requestData = try JSONEncoder().encode(request)
    let _: Data = try await withCheckedThrowingContinuation { continuation in
        proxy.sendRequest(requestData) { responseData, error in
            resumeXPCReply(responseData, error: error, continuation: continuation)
        }
    }
}

private func sendRequest(
    _ request: DaemonXPCRequest,
    to service: DaemonXPCExportedService
) async throws -> DaemonXPCResponse {
    let requestData = try JSONEncoder().encode(request)
    let responseData: Data = try await withCheckedThrowingContinuation { continuation in
        service.sendRequest(requestData) { responseData, error in
            resumeXPCReply(responseData, error: error, continuation: continuation)
        }
    }
    return try JSONDecoder().decode(DaemonXPCResponse.self, from: responseData)
}

private func requireReservation(
    for correlationID: UUID,
    in registry: XPCConnectionTaskRegistry
) throws -> XPCConnectionTaskRegistry.Reservation {
    guard case .reserved(let reservation) = registry.reserve(id: correlationID) else {
        throw XPCIdentityTestError.reservationUnavailable
    }
    return reservation
}

private func sendImportRequest(
    _ request: DaemonXPCRequest,
    over connection: NSXPCConnection
) async throws {
    let proxy = try daemonProxy(for: connection)
    let requestData = try JSONEncoder().encode(request)
    let pipe = Pipe()
    pipe.fileHandleForWriting.closeFile()
    defer { pipe.fileHandleForReading.closeFile() }
    let _: Data = try await withCheckedThrowingContinuation { continuation in
        proxy.importImage(
            requestData,
            readOnlyFileHandle: pipe.fileHandleForReading
        ) { responseData, error in
            resumeXPCReply(responseData, error: error, continuation: continuation)
        }
    }
}

private func daemonProxy(for connection: NSXPCConnection) throws -> PXEDaemonXPCProtocol {
    guard let proxy = connection.remoteObjectProxy as? PXEDaemonXPCProtocol else {
        throw XPCIdentityTestError.proxyUnavailable
    }
    return proxy
}

private func resumeXPCReply(
    _ responseData: Data?,
    error: NSError?,
    continuation: CheckedContinuation<Data, any Error>
) {
    if let error {
        continuation.resume(throwing: error)
    } else if let responseData {
        continuation.resume(returning: responseData)
    } else {
        continuation.resume(throwing: XPCIdentityTestError.missingReply)
    }
}

private enum XPCIdentityTestError: Error {
    case proxyUnavailable
    case missingReply
    case reservationUnavailable
}
