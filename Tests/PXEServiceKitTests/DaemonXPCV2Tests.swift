import Foundation
import PXECore
import Security
import Testing
@testable import PXEServiceKit

@Suite("Daemon XPC v10 contract")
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

    @Test("start requests validate trusted helper startup configuration")
    func startRequestValidation() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_090)
        let maxLengthInterface = DaemonXPCRequest(
            issuedAt: now,
            deadline: now.addingTimeInterval(30),
            payload: .start(.init(
                interfaceName: String(repeating: "x", count: 64),
                address: "192.168.1.10",
                httpPort: 8080,
                proxyModeOnly: true
            ))
        )
        try maxLengthInterface.validate(at: now)
        let valid = DaemonXPCRequest(
            issuedAt: now,
            deadline: now.addingTimeInterval(30),
            payload: .start(.init(interfaceName: "en0", address: "192.168.1.10", httpPort: 8080, proxyModeOnly: true))
        )
        let decodedValid = try JSONDecoder().decode(
            DaemonXPCRequest.self,
            from: JSONEncoder().encode(valid)
        )
        #expect(decodedValid == valid)
        try decodedValid.validate(at: now)

        let punctuationAndSuffixValid = DaemonXPCRequest(
            issuedAt: now,
            deadline: now.addingTimeInterval(30),
            payload: .start(.init(interfaceName: "en-0_.", address: "192.168.1.10", httpPort: 8080, proxyModeOnly: true))
        )
        try punctuationAndSuffixValid.validate(at: now)

        let invalidInterfaceNames = [
            DaemonStartPayload(interfaceName: "", address: "192.168.1.10", httpPort: 8080),
            DaemonStartPayload(interfaceName: String(repeating: "x", count: 65), address: "192.168.1.10", httpPort: 8080),
            DaemonStartPayload(interfaceName: " en0", address: "192.168.1.10", httpPort: 8080),
            DaemonStartPayload(interfaceName: "en0 ", address: "192.168.1.10", httpPort: 8080),
            DaemonStartPayload(interfaceName: "en 0", address: "192.168.1.10", httpPort: 8080),
            DaemonStartPayload(interfaceName: "en0\nbad", address: "192.168.1.10", httpPort: 8080),
            DaemonStartPayload(interfaceName: "en0/bad", address: "192.168.1.10", httpPort: 8080),
            DaemonStartPayload(interfaceName: ".en0", address: "192.168.1.10", httpPort: 8080),
            DaemonStartPayload(interfaceName: "-en0", address: "192.168.1.10", httpPort: 8080),
            DaemonStartPayload(interfaceName: String(repeating: "a", count: 31) + "é", address: "192.168.1.10", httpPort: 8080),
            DaemonStartPayload(interfaceName: "en0", address: "localhost", httpPort: 8080),
            DaemonStartPayload(interfaceName: "en0", address: "192.168.1.1", httpPort: 0),
            DaemonStartPayload(interfaceName: "en0", address: "192.168.1.1", httpPort: 70000),
            DaemonStartPayload(interfaceName: "en0", address: "192.168.1.1", httpPort: 8080, proxyModeOnly: false),
        ]

        for payload in invalidInterfaceNames {
            let invalid = DaemonXPCRequest(
                issuedAt: now,
                deadline: now.addingTimeInterval(30),
                payload: .start(payload)
            )
            #expect(throws: Error.self) {
                try invalid.validate(at: now)
            }
        }
    }

    @Test("claim-management-owner requests validate authorization proof envelopes")
    func claimManagementOwnerRequestValidation() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_095)
        let exactProofLength = MemoryLayout<AuthorizationExternalForm>.size
        let valid = DaemonXPCRequest(
            issuedAt: now,
            deadline: now.addingTimeInterval(30),
            payload: .claimManagementOwner(.init(
                authorizationExternalForm: Data(repeating: 4, count: exactProofLength)
            ))
        )
        try valid.validate(at: now)

        let invalidLengths = [0, exactProofLength - 1, exactProofLength + 1, exactProofLength * 2]
        for length in invalidLengths where length >= 0 {
            let invalid = DaemonXPCRequest(
                issuedAt: now,
                deadline: now.addingTimeInterval(30),
                payload: .claimManagementOwner(.init(
                    authorizationExternalForm: Data(repeating: 4, count: length)
                ))
            )
            #expect(throws: ServiceError.self) {
                try invalid.validate(at: now)
            }
        }
    }

    @Test("heartbeat requests validate process identifier bounds")
    func heartbeatRequestValidation() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_095)
        let valid = DaemonXPCRequest(
            issuedAt: now,
            deadline: now.addingTimeInterval(30),
            payload: .heartbeat(.init(processIdentifier: 99))
        )
        try valid.validate(at: now)

        let invalid = DaemonXPCRequest(
            issuedAt: now,
            deadline: now.addingTimeInterval(30),
            payload: .heartbeat(.init(processIdentifier: 0))
        )
        #expect(throws: ServiceError.self) {
            try invalid.validate(at: now)
        }
    }

    @Test("stop requests validate operational bounds")
    func stopRequestValidation() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_100)
        let valid = DaemonXPCRequest(
            issuedAt: now,
            deadline: now.addingTimeInterval(30),
            payload: .stop(.init(reason: "maintenance", gracePeriod: 10))
        )
        try valid.validate(at: now)

        let nanGrace = DaemonXPCRequest(
            issuedAt: now,
            deadline: now.addingTimeInterval(30),
            payload: .stop(.init(reason: "invalidGrace", gracePeriod: Double.nan))
        )
        #expect(throws: ServiceError.self) {
            try nanGrace.validate(at: now)
        }

        let oversizedReason = DaemonXPCRequest(
            issuedAt: now,
            deadline: now.addingTimeInterval(30),
            payload: .stop(.init(reason: String(repeating: "x", count: DaemonStopPayload.maximumReasonLength + 1)))
        )
        #expect(throws: ServiceError.self) {
            try oversizedReason.validate(at: now)
        }
    }

    @Test("import requests validate filename transport invariants")
    func importRequestValidation() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_120)
        let valid = DaemonXPCRequest(
            issuedAt: now,
            deadline: now.addingTimeInterval(30),
            payload: .importImage(.init(originalFilename: "installer.iso", preferredDisplayName: "Installer ISO"))
        )
        try valid.validate(at: now)

        let boundaryName = String(repeating: "i", count: 251) + ".iso"
        let boundaryDisplayName = String(repeating: "n", count: 120)
        let boundary = DaemonXPCRequest(
            issuedAt: now,
            deadline: now.addingTimeInterval(30),
            payload: .importImage(.init(
                originalFilename: boundaryName,
                preferredDisplayName: boundaryDisplayName
            ))
        )
        try boundary.validate(at: now)

        let oversizedName = DaemonXPCRequest(
            issuedAt: now,
            deadline: now.addingTimeInterval(30),
            payload: .importImage(.init(originalFilename: String(repeating: "x", count: 256)))
        )
        #expect(throws: ServiceError.self) {
            try oversizedName.validate(at: now)
        }

        let invalidPayloads = [
            DaemonImportPayload(originalFilename: ""),
            DaemonImportPayload(originalFilename: "unsafe/path.iso"),
            DaemonImportPayload(originalFilename: "image.txt"),
            DaemonImportPayload(
                originalFilename: "installer.iso",
                preferredDisplayName: String(repeating: "n", count: 121)
            )
        ]

        for payload in invalidPayloads {
            let invalid = DaemonXPCRequest(
                issuedAt: now,
                deadline: now.addingTimeInterval(30),
                payload: .importImage(payload)
            )
            #expect(throws: ServiceError.self) {
                try invalid.validate(at: now)
            }
        }
    }

    @Test("diagnostic requests validate networking invariants")
    func diagnosticsRequestValidation() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_130)
        let valid = DaemonXPCRequest(
            issuedAt: now,
            deadline: now.addingTimeInterval(30),
            payload: .diagnostics(.init(selectedInterface: "en0", address: "192.168.1.10", httpPort: 8080))
        )
        try valid.validate(at: now)

        let boundaryInterface = DaemonXPCRequest(
            issuedAt: now,
            deadline: now.addingTimeInterval(30),
            payload: .diagnostics(.init(selectedInterface: String(repeating: "x", count: 32), address: nil))
        )
        try boundaryInterface.validate(at: now)

        let boundaryPort = DaemonXPCRequest(
            issuedAt: now,
            deadline: now.addingTimeInterval(30),
            payload: .diagnostics(.init(selectedInterface: nil, address: nil, httpPort: 65_535))
        )
        try boundaryPort.validate(at: now)

        let invalidPayloads = [
            DaemonDiagnosticPayload(selectedInterface: "", address: "192.168.1.10", httpPort: 8080),
            DaemonDiagnosticPayload(selectedInterface: " en0", address: "192.168.1.10", httpPort: 8080),
            DaemonDiagnosticPayload(selectedInterface: "en0 ", address: "192.168.1.10", httpPort: 8080),
            DaemonDiagnosticPayload(selectedInterface: "en 0", address: "192.168.1.10", httpPort: 8080),
            DaemonDiagnosticPayload(selectedInterface: "en0\nbad", address: "192.168.1.10", httpPort: 8080),
            DaemonDiagnosticPayload(selectedInterface: "en0/bad", address: "192.168.1.10", httpPort: 8080),
            DaemonDiagnosticPayload(selectedInterface: "en0", address: "localhost", httpPort: 8080),
            DaemonDiagnosticPayload(selectedInterface: "en0", address: "192.168.1.10", httpPort: 0),
            DaemonDiagnosticPayload(selectedInterface: "en0", address: "bad-address", httpPort: 8080),
            DaemonDiagnosticPayload(selectedInterface: String(repeating: "a", count: 31) + "é", address: nil, httpPort: 8080),
            DaemonDiagnosticPayload(selectedInterface: String(repeating: "x", count: 33), address: nil, httpPort: 8080),
            DaemonDiagnosticPayload(selectedInterface: nil, address: nil, httpPort: 65_536),
        ]

        for payload in invalidPayloads {
            let invalid = DaemonXPCRequest(
                issuedAt: now,
                deadline: now.addingTimeInterval(30),
                payload: .diagnostics(payload)
            )
            #expect(throws: Error.self) {
                try invalid.validate(at: now)
            }
        }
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

    @Test("maximum download history remains below the XPC response cap")
    func maximumDownloadListingIsTransportBounded() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_175)
        let provider = DownloadProviderManifest.builtInUbuntu
        let verified = try DownloadProviderManifest.verifiedBuiltInUbuntu()
        let artifact = try #require(provider.artifacts.first)
        let events = (0..<DownloadJob.maximumEvents).map { index in
            DownloadJobEvent(
                sequence: UInt64(index),
                timestamp: now.addingTimeInterval(Double(index)),
                kind: index == DownloadJob.maximumEvents - 1 ? .failed : .progress,
                message: String(repeating: "x", count: 1_024)
            )
        }
        let jobs = (0..<DownloadListing.maximumJobs).map { index in
            DownloadJob(
                id: UUID(),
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
                stagingRelativePath: "jobs/\(index).part",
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
            providers: [provider],
            providerManifestSHA256: [provider.providerID: verified.manifestSHA256],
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

    @Test("library source listing requests validate bounded image limits")
    func librarySourceListingRequestValidation() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_225)
        let valid = DaemonXPCRequest(
            issuedAt: now,
            deadline: now.addingTimeInterval(30),
            payload: .listLibrarySources(.init(imageLimit: 1))
        )
        try valid.validate(at: now)

        let maximum = DaemonXPCRequest(
            issuedAt: now,
            deadline: now.addingTimeInterval(30),
            payload: .listLibrarySources(.init(imageLimit: LibrarySourceListingRequest.maximumImageLimit))
        )
        try maximum.validate(at: now)

        for limit in [0, LibrarySourceListingRequest.maximumImageLimit + 1] {
            let invalid = DaemonXPCRequest(
                issuedAt: now,
                deadline: now.addingTimeInterval(30),
                payload: .listLibrarySources(.init(imageLimit: limit))
            )
            #expect(throws: Error.self) {
                try invalid.validate(at: now)
            }
        }
    }

    @Test("library source listing responses validate requested limits and source filter")
    func librarySourceListingResponseValidation() throws {
        let requestTimestamp = Date(timeIntervalSince1970: 2_000_000_230)
        let sourceID = UUID()
        let requestedSource = LibrarySource(
            id: sourceID,
            name: "requested source",
            bookmarkData: Data([0x0a]),
            folderDisplayHint: "/Volumes/Library"
        )
        let requested = DaemonXPCRequest(
            issuedAt: requestTimestamp,
            deadline: requestTimestamp.addingTimeInterval(30),
            payload: .listLibrarySources(.init(sourceID: sourceID, imageLimit: 1))
        )
        let validListing = LibrarySourceListing(
            sources: [requestedSource],
            images: [
                DiscoveredLibraryImage(
                    id: UUID(),
                    sourceID: sourceID,
                    relativePath: "ubuntu.iso",
                    filename: "ubuntu.iso",
                    byteCount: 512,
                    modificationDate: requestTimestamp,
                    fileResourceIdentifier: nil,
                    volumeIdentifier: nil,
                    discoveredAt: requestTimestamp,
                    availability: .available,
                    lastSeenAt: requestTimestamp
                )
            ]
        )
        let validResponse = DaemonXPCResponse.success(
            for: requested,
            payload: .librarySourcesListed(validListing),
            completedAt: requestTimestamp.addingTimeInterval(1)
        )
        try validResponse.validate(for: requested)

        let tooManyImages = LibrarySourceListing(
            sources: [],
            images: [
                validListing.images[0],
                DiscoveredLibraryImage(
                    id: UUID(),
                    sourceID: sourceID,
                    relativePath: "ubuntu-2.iso",
                    filename: "ubuntu-2.iso",
                    byteCount: 512,
                    modificationDate: requestTimestamp,
                    fileResourceIdentifier: nil,
                    volumeIdentifier: nil,
                    discoveredAt: requestTimestamp,
                    availability: .available,
                    lastSeenAt: requestTimestamp
                )
            ]
        )
        let overLimit = DaemonXPCResponse.success(
            for: requested,
            payload: .librarySourcesListed(tooManyImages),
            completedAt: requestTimestamp.addingTimeInterval(1)
        )
        #expect(throws: LibrarySourceContractError.self) {
            try overLimit.validate(for: requested)
        }

        let wrongSource = DaemonXPCRequest(
            issuedAt: requestTimestamp,
            deadline: requestTimestamp.addingTimeInterval(30),
            payload: .listLibrarySources(.init(sourceID: UUID(), imageLimit: 2))
        )
        let wrongSourceMetadata = LibrarySource(
            id: UUID(),
            name: "wrong source",
            bookmarkData: Data([0x0b]),
            folderDisplayHint: "/Volumes/Library"
        )
        let crossSourceListing = LibrarySourceListing(
            sources: [wrongSourceMetadata],
            images: [
                DiscoveredLibraryImage(
                    id: UUID(),
                    sourceID: UUID(),
                    relativePath: "ubuntu.iso",
                    filename: "ubuntu.iso",
                    byteCount: 512,
                    modificationDate: requestTimestamp,
                    fileResourceIdentifier: nil,
                    volumeIdentifier: nil,
                    discoveredAt: requestTimestamp,
                    availability: .available,
                    lastSeenAt: requestTimestamp
                )
            ]
        )
        let wrongSourceResponse = DaemonXPCResponse.success(
            for: wrongSource,
            payload: .librarySourcesListed(crossSourceListing),
            completedAt: requestTimestamp.addingTimeInterval(1)
        )
        #expect(throws: LibrarySourceContractError.self) {
            try wrongSourceResponse.validate(for: wrongSource)
        }

        let listingWithoutSourceFilter = DaemonXPCRequest(
            issuedAt: requestTimestamp,
            deadline: requestTimestamp.addingTimeInterval(30),
            payload: .listLibrarySources(.init(sourceID: nil, imageLimit: 2))
        )
        let unreportedSourceID = UUID()
        let unreportedImageListing = LibrarySourceListing(
            sources: [requestedSource],
            images: [
                DiscoveredLibraryImage(
                    id: UUID(),
                    sourceID: unreportedSourceID,
                    relativePath: "ubuntu.iso",
                    filename: "ubuntu.iso",
                    byteCount: 512,
                    modificationDate: requestTimestamp,
                    fileResourceIdentifier: nil,
                    volumeIdentifier: nil,
                    discoveredAt: requestTimestamp,
                    availability: .available,
                    lastSeenAt: requestTimestamp
                )
            ]
        )
        let unreportedSourceResponse = DaemonXPCResponse.success(
            for: listingWithoutSourceFilter,
            payload: .librarySourcesListed(unreportedImageListing),
            completedAt: requestTimestamp.addingTimeInterval(1)
        )
        #expect(throws: LibrarySourceContractError.self) {
            try unreportedSourceResponse.validate(for: listingWithoutSourceFilter)
        }

        let duplicateSourceListing = LibrarySourceListing(
            sources: [requestedSource, requestedSource],
            images: []
        )
        let duplicateSourceResponse = DaemonXPCResponse.success(
            for: requested,
            payload: .librarySourcesListed(duplicateSourceListing),
            completedAt: requestTimestamp.addingTimeInterval(1)
        )
        #expect(throws: LibrarySourceContractError.self) {
            try duplicateSourceResponse.validate(for: requested)
        }
    }

    @Test("library source mutation responses validate listing contracts")
    func librarySourceMutationResponseValidation() throws {
        let requestTimestamp = Date(timeIntervalSince1970: 2_000_000_340)
        let sourceID = UUID()
        let source = LibrarySource(
            id: sourceID,
            name: "mutable source",
            bookmarkData: Data([0x01, 0x02]),
            folderDisplayHint: "/Volumes/Mutable"
        )
        let matchedImage = DiscoveredLibraryImage(
            id: UUID(),
            sourceID: sourceID,
            relativePath: "macos.iso",
            filename: "macos.iso",
            byteCount: 2_000,
            modificationDate: requestTimestamp,
            fileResourceIdentifier: nil,
            volumeIdentifier: nil,
            discoveredAt: requestTimestamp,
            availability: .available,
            lastSeenAt: requestTimestamp
        )
        let validMutationListing = LibrarySourceListing(
            sources: [source],
            images: [matchedImage]
        )

        let upsertRequest = DaemonXPCRequest(
            issuedAt: requestTimestamp,
            deadline: requestTimestamp.addingTimeInterval(30),
            payload: .upsertLibrarySource(.init(source: source))
        )
        let upsertResponse = DaemonXPCResponse.success(
            for: upsertRequest,
            payload: .librarySourceUpserted(validMutationListing),
            completedAt: requestTimestamp.addingTimeInterval(1)
        )
        try upsertResponse.validate(for: upsertRequest)

        let removeRequest = DaemonXPCRequest(
            issuedAt: requestTimestamp,
            deadline: requestTimestamp.addingTimeInterval(30),
            payload: .removeLibrarySource(.init(sourceID: sourceID))
        )
        let removeResponse = DaemonXPCResponse.success(
            for: removeRequest,
            payload: .librarySourceRemoved(validMutationListing),
            completedAt: requestTimestamp.addingTimeInterval(1)
        )
        try removeResponse.validate(for: removeRequest)

        let commitRequest = DaemonXPCRequest(
            issuedAt: requestTimestamp,
            deadline: requestTimestamp.addingTimeInterval(30),
            payload: .commitLibrarySourceScan(.init(
                result: LibrarySourceScanResult(
                    sourceID: sourceID,
                    startedAt: requestTimestamp,
                    outcome: .completed,
                    availability: .available
                )
            ))
        )
        let commitResponse = DaemonXPCResponse.success(
            for: commitRequest,
            payload: .librarySourceScanCommitted(validMutationListing),
            completedAt: requestTimestamp.addingTimeInterval(1)
        )
        try commitResponse.validate(for: commitRequest)

        let oversizedImages = (0..<LibrarySourceListingRequest.maximumImageLimit + 1).map { index in
            DiscoveredLibraryImage(
                id: UUID(),
                sourceID: sourceID,
                relativePath: "\(index)-other.iso",
                filename: "\(index)-other.iso",
                byteCount: 1_024,
                modificationDate: requestTimestamp,
                fileResourceIdentifier: nil,
                volumeIdentifier: nil,
                discoveredAt: requestTimestamp,
                availability: .available,
                lastSeenAt: requestTimestamp
            )
        }
        let oversizedResponse = DaemonXPCResponse.success(
            for: upsertRequest,
            payload: .librarySourceUpserted(.init(sources: [source], images: oversizedImages)),
            completedAt: requestTimestamp.addingTimeInterval(1)
        )
        #expect(throws: LibrarySourceContractError.self) {
            try oversizedResponse.validate(for: upsertRequest)
        }

        let mismatchedCommitResponse = DaemonXPCResponse.success(
            for: commitRequest,
            payload: .librarySourceScanCommitted(.init(
                sources: [source],
                images: [
                    DiscoveredLibraryImage(
                        id: UUID(),
                        sourceID: UUID(),
                        relativePath: "other.iso",
                        filename: "other.iso",
                        byteCount: 64,
                        modificationDate: requestTimestamp,
                        fileResourceIdentifier: nil,
                        volumeIdentifier: nil,
                        discoveredAt: requestTimestamp,
                        availability: .available,
                        lastSeenAt: requestTimestamp
                    )
                ]
            )),
            completedAt: requestTimestamp.addingTimeInterval(1)
        )
        #expect(throws: LibrarySourceContractError.self) {
            try mismatchedCommitResponse.validate(for: commitRequest)
        }
    }

    @Test("image removal responses enforce embedded command binding")
    func imageRemovalResponseBindsToRequestCommand() throws {
        let requestTimestamp = Date(timeIntervalSince1970: 2_000_000_430)
        let imageID = UUID()
        let preflightRequest = DaemonXPCRequest(
            issuedAt: requestTimestamp,
            deadline: requestTimestamp.addingTimeInterval(30),
            payload: .preflightImageRemoval(.init(imageID: imageID, targets: [.managedISOCopy]))
        )
        let preflight = ImageRemovalPreflight(
            imageID: imageID,
            catalogRevision: 1,
            resolvedTargets: [],
            blockers: []
        )
        let preflightResponse = DaemonXPCResponse.success(
            for: preflightRequest,
            payload: .imageRemovalPrepared(.init(commandID: preflightRequest.commandID, preflight: preflight)),
            completedAt: requestTimestamp.addingTimeInterval(1)
        )
        try preflightResponse.validate(for: preflightRequest)

        let invalidPreflightResponse = DaemonXPCResponse.success(
            for: preflightRequest,
            payload: .imageRemovalPrepared(.init(commandID: UUID(), preflight: preflight)),
            completedAt: requestTimestamp.addingTimeInterval(1)
        )
        #expect(throws: DaemonXPCContractError.self) {
            try invalidPreflightResponse.validate(for: preflightRequest)
        }

        let removeRequest = DaemonXPCRequest(
            issuedAt: requestTimestamp,
            deadline: requestTimestamp.addingTimeInterval(30),
            payload: .removeImage(.init(confirmationToken: UUID()))
        )
        let audit = ImageRemovalAuditResult(
            operationID: UUID(),
            imageID: imageID,
            removedTargets: [],
            catalogRevision: 1,
            cleanupPending: false,
            message: "ok"
        )
        let removeResponse = DaemonXPCResponse.success(
            for: removeRequest,
            payload: .imageRemoved(.init(commandID: removeRequest.commandID, auditResult: audit)),
            completedAt: requestTimestamp.addingTimeInterval(1)
        )
        try removeResponse.validate(for: removeRequest)

        let invalidRemoveResponse = DaemonXPCResponse.success(
            for: removeRequest,
            payload: .imageRemoved(.init(commandID: UUID(), auditResult: audit)),
            completedAt: requestTimestamp.addingTimeInterval(1)
        )
        #expect(throws: DaemonXPCContractError.self) {
            try invalidRemoveResponse.validate(for: removeRequest)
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

    @Test("version and bounded deadline validation fail closed")
    func versionAndDeadlineValidation() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let payload = DaemonXPCRequestPayload.snapshot(.init())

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

    @Test("snapshot responses validate service-snapshot contract")
    func snapshotResponseValidation() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_010)
        let validSnapshot = ServiceSnapshot(
            revision: 11,
            sessions: .unavailable(observedAt: now, reason: "sessions not implemented"),
            throughput: .available(
                value: ThroughputSnapshot(
                    bytesPerSecond: 0,
                    totalBytesServed: 0,
                    activeHTTPConnections: 0
                ),
                observedAt: now
            ),
            activeTransferCount: .unavailable(observedAt: now, reason: "active transfers not implemented"),
            updatedAt: now
        )

        var unsupportedSchemaSnapshot = validSnapshot
        unsupportedSchemaSnapshot.schemaVersion = 0

        let repeatedComponent = ServiceComponentSnapshot(
            kind: .proxyDHCP,
            lifecycle: .running,
            observedAt: now,
            lastTransitionAt: now
        )
        let duplicatedKindSnapshot = ServiceSnapshot(
            revision: 11,
            services: [repeatedComponent, repeatedComponent],
            sessions: .unavailable(observedAt: now, reason: "sessions not implemented"),
            throughput: .unavailable(observedAt: now, reason: "throughput not implemented"),
            activeTransferCount: .unavailable(observedAt: now, reason: "active transfers not implemented"),
            updatedAt: now
        )

        let invalidSnapshots: [(String, ServiceSnapshot)] = [
            ("unsupported schema", unsupportedSchemaSnapshot),
            ("duplicated service component kind", duplicatedKindSnapshot)
        ]
        for (label, invalidSnapshot) in invalidSnapshots {
            #expect(throws: ServiceSnapshotContractError.self, "snapshot is invalid: \(label)") {
                try invalidSnapshot.validate()
            }
        }

        let requests: [(DaemonXPCRequest, (ServiceSnapshot) -> DaemonXPCResponsePayload)] = [
            (.init(issuedAt: now, deadline: now.addingTimeInterval(10), payload: .snapshot(.init())), { .snapshot($0) }),
            (
                .init(
                    issuedAt: now,
                    deadline: now.addingTimeInterval(10),
                    payload: .claimManagementOwner(.init(authorizationExternalForm: Data(repeating: 4, count: MemoryLayout<AuthorizationExternalForm>.size))
                )),
                { .managementOwnerClaimed($0) }
            ),
            (
                .init(
                    issuedAt: now,
                    deadline: now.addingTimeInterval(10),
                    payload: .start(.init(interfaceName: "en0", address: "192.168.1.10", httpPort: 8080, proxyModeOnly: true))
                ),
                { .serverStarted($0) }
            ),
            (.init(issuedAt: now, deadline: now.addingTimeInterval(10), payload: .stop(.init(reason: "maintenance"))), { .serverStopped($0) }),
            (.init(issuedAt: now, deadline: now.addingTimeInterval(10), payload: .heartbeat(.init(processIdentifier: 100))), { .heartbeatAccepted($0) }),
            (.init(issuedAt: now, deadline: now.addingTimeInterval(10), payload: .importImage(.init(originalFilename: "installer.iso"))), { .imageImported($0) }),
            (
                .init(issuedAt: now, deadline: now.addingTimeInterval(10), payload: .diagnostics(.init(selectedInterface: "en0", address: "192.168.1.10", httpPort: 8080))),
                { .diagnosticsCompleted($0) }
            ),
        ]

        for (request, responsePayload) in requests {
            let validResponse = DaemonXPCResponse.success(
                for: request,
                payload: responsePayload(validSnapshot),
                completedAt: now.addingTimeInterval(1)
            )
            try validResponse.validate(for: request)

            for (_, invalidSnapshot) in invalidSnapshots {
                #expect(throws: ServiceSnapshotContractError.self) {
                    try DaemonXPCResponse.success(
                        for: request,
                        payload: responsePayload(invalidSnapshot),
                        completedAt: now.addingTimeInterval(1)
                    ).validate(for: request)
                }
            }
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

    @Test("request cancellation works before and after task registration")
    func cancellationRegistry() async {
        let registry = XPCConnectionTaskRegistry()
        let firstID = UUID()
        let first = Task<Void, Never> {
            while !Task.isCancelled { await Task.yield() }
        }
        registry.register(first, id: firstID)
        registry.cancel(firstID)
        await first.value
        #expect(first.isCancelled)

        let secondID = UUID()
        registry.cancel(secondID)
        let second = Task<Void, Never> {
            while !Task.isCancelled { await Task.yield() }
        }
        registry.register(second, id: secondID)
        await second.value
        #expect(second.isCancelled)
    }

    @Test("connection invalidation detaches a task that never returns by the drain deadline")
    func boundedInvalidationDrain() async {
        let registry = XPCConnectionTaskRegistry()
        let gate = SuspendedTaskGate()
        let task = Task<Void, Never> { await gate.wait() }
        registry.register(task, id: UUID())

        let clock = ContinuousClock()
        let started = clock.now
        let fullyDrained = await registry.invalidateAndDrain(timeout: 0.05)
        let elapsed = started.duration(to: clock.now)

        #expect(!fullyDrained)
        #expect(registry.activeTaskCount == 0)
        // The implementation deadline is 50 ms. Keep a generous wall-clock
        // ceiling because this suite intentionally saturates the cooperative
        // executor when all service tests run in parallel.
        #expect(elapsed < .seconds(3))
        #expect(task.isCancelled)

        // Let the synthetic non-cooperative task finish so the test itself
        // leaves no suspended work behind.
        gate.release()
        await task.value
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
