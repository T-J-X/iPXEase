import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Library source-observation XPC v20 contract")
struct SourceObservationXPCTests {
    private let sourceID = UUID(uuidString: "B2000000-0000-0000-0000-000000000001")!
    private let observationID = UUID(uuidString: "B2000000-0000-0000-0000-000000000002")!
    private let imageID = UUID(uuidString: "B2000000-0000-0000-0000-000000000003")!
    private let locationID = UUID(uuidString: "B2000000-0000-0000-0000-000000000004")!
    private let timestamp = Date(timeIntervalSince1970: 2_000_300_000)

    @Test("reconciliation request and response round-trip with exact bindings")
    func roundTripAndResponseBinding() throws {
        let requestPayload = reconciliationRequest()
        let request = DaemonXPCRequest(
            commandID: UUID(uuidString: "B2000000-0000-0000-0000-000000000005")!,
            correlationID: UUID(uuidString: "B2000000-0000-0000-0000-000000000006")!,
            issuedAt: timestamp,
            payload: .reconcileLibrarySourceObservation(requestPayload)
        )
        let result = reconciliationResult(commandID: request.commandID)
        let response = DaemonXPCResponse.success(
            for: request,
            payload: .librarySourceObservationReconciled(result),
            completedAt: timestamp.addingTimeInterval(1)
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let decoder = JSONDecoder()
        let decodedRequest = try decoder.decode(DaemonXPCRequest.self, from: encoder.encode(request))
        let decodedResponse = try decoder.decode(DaemonXPCResponse.self, from: encoder.encode(response))

        #expect(decodedRequest == request)
        #expect(decodedResponse == response)
        #expect(decodedRequest.kind == .reconcileLibrarySourceObservation)
        #expect(decodedResponse.kind == .reconcileLibrarySourceObservation)
        try decodedRequest.validate(at: timestamp)
        try decodedResponse.validate(for: decodedRequest)
        #expect(
            try decodedResponse.successPayload(for: decodedRequest)
                == .librarySourceObservationReconciled(result)
        )

        var wrongCommand = result
        wrongCommand.commandID = UUID()
        #expect(throws: LibrarySourceContractError.self) {
            try DaemonXPCResponse.success(
                for: request,
                payload: .librarySourceObservationReconciled(wrongCommand),
                completedAt: timestamp.addingTimeInterval(1)
            ).validate(for: request)
        }

        var wrongObservation = result
        wrongObservation.observationID = UUID()
        #expect(throws: LibrarySourceContractError.self) {
            try DaemonXPCResponse.success(
                for: request,
                payload: .librarySourceObservationReconciled(wrongObservation),
                completedAt: timestamp.addingTimeInterval(1)
            ).validate(for: request)
        }
    }

    @Test("reconciliation uses the long descriptor lane and current protocol")
    func timeoutAdmissionAndVersion() throws {
        let request = DaemonXPCRequest(
            issuedAt: timestamp,
            payload: .reconcileLibrarySourceObservation(reconciliationRequest())
        )
        #expect(BackendCapabilities.protocolVersion == 23)
        #expect(request.kind.workClass == .importDescriptor)
        #expect(request.deadline.timeIntervalSince(request.issuedAt) == 7_200)
        try request.validate(at: timestamp)
    }

    @Test("current descriptor mutation rejects a lease-free request and legacy protocol")
    func currentMutationRequiresLease() throws {
        let request = DaemonXPCRequest(
            issuedAt: timestamp,
            payload: .reconcileLibrarySourceObservation(reconciliationRequest())
        )
        #expect(throws: DaemonXPCContractError.sourceLeaseRequired) {
            try request.validateCurrentSourceLeaseMutation(at: timestamp)
        }
        var legacy = request
        legacy.protocolVersion = BackendCapabilities.previousProtocolVersion
        #expect(throws: DaemonXPCContractError.unsupportedVersion(BackendCapabilities.previousProtocolVersion)) {
            try legacy.validateCurrentSourceLeaseMutation(at: timestamp)
        }

        let preparation = DaemonXPCRequest(
            issuedAt: timestamp,
            payload: .prepareReferencedImage(.init(
                imageID: imageID,
                referencedLocationID: locationID,
                expectedCatalogRevision: 12,
                sourceID: sourceID,
                observationID: observationID,
                expectedSourceRevision: 8,
                observationFingerprintSHA256: String(repeating: "a", count: 64),
                expectedSHA256: String(repeating: "b", count: 64),
                expectedByteCount: 4_294_967_296
            ))
        )
        #expect(throws: DaemonXPCContractError.sourceLeaseRequired) {
            try preparation.validateCurrentSourceLeaseMutation(at: timestamp)
        }
    }

    @Test("exported descriptor routes return a typed lease-required failure")
    func exportedMutationRequiresLease() throws {
        let service = exportedService()
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let issuedAt = Date()
        let requests = [
            DaemonXPCRequest(
                issuedAt: issuedAt,
                payload: .reconcileLibrarySourceObservation(reconciliationRequest())
            ),
            DaemonXPCRequest(
                issuedAt: issuedAt,
                payload: .prepareReferencedImage(.init(
                    imageID: imageID,
                    referencedLocationID: locationID,
                    expectedCatalogRevision: 12,
                    sourceID: sourceID,
                    observationID: observationID,
                    expectedSourceRevision: 8,
                    observationFingerprintSHA256: String(repeating: "a", count: 64),
                    expectedSHA256: String(repeating: "b", count: 64),
                    expectedByteCount: 4_294_967_296
                ))
            ),
        ]

        for request in requests {
            var responseData: Data?
            var transportError: NSError?
            switch request.kind {
            case .reconcileLibrarySourceObservation:
                service.reconcileLibrarySourceObservation(
                    try encoder.encode(request),
                    readOnlyFileHandle: .standardInput
                ) { data, error in
                    responseData = data
                    transportError = error
                }
            case .prepareReferencedImage:
                service.prepareReferencedImage(
                    try encoder.encode(request),
                    readOnlyFileHandle: .standardInput
                ) { data, error in
                    responseData = data
                    transportError = error
                }
            default:
                Issue.record("Unexpected mutation request kind")
                continue
            }
            #expect(transportError == nil)
            let response = try decoder.decode(
                DaemonXPCResponse.self,
                from: try #require(responseData)
            )
            #expect(response.failure?.code == "sourceLeaseRequired")
        }
    }

    @Test("response evidence is redacted from bookmark authority")
    func responseRedaction() throws {
        let request = DaemonXPCRequest(
            issuedAt: timestamp,
            payload: .reconcileLibrarySourceObservation(reconciliationRequest())
        )
        let response = DaemonXPCResponse.success(
            for: request,
            payload: .librarySourceObservationReconciled(
                reconciliationResult(commandID: request.commandID)
            ),
            completedAt: timestamp.addingTimeInterval(1)
        )
        try response.validate(for: request)
        let encoded = try JSONEncoder().encode(response)
        let json = String(decoding: encoded, as: UTF8.self)
        #expect(!json.contains("bookmarkData"))
        #expect(!json.contains("bookmarkSHA256"))
        #expect(!json.contains("absolutePath"))
    }

    @Test("dedicated file-handle methods reject payloads for the wrong operation")
    func wrongFileHandleMethod() throws {
        let service = exportedService()
        let now = Date()
        let reconciliation = DaemonXPCRequest(
            issuedAt: now,
            payload: .reconcileLibrarySourceObservation(reconciliationRequest())
        )
        let attachment = DaemonXPCRequest(
            issuedAt: now,
            payload: .attachImageLocation(.init(
                imageID: imageID,
                expectedRevision: 1,
                originalFilename: "selected.iso",
                bookmarkData: Data([0x11, 0x12])
            ))
        )
        let preparation = DaemonXPCRequest(
            issuedAt: now,
            payload: .prepareReferencedImage(.init(
                imageID: imageID,
                referencedLocationID: locationID,
                expectedCatalogRevision: 12,
                sourceID: sourceID,
                observationID: observationID,
                expectedSourceRevision: 8,
                observationFingerprintSHA256: String(repeating: "a", count: 64),
                expectedSHA256: String(repeating: "b", count: 64),
                expectedByteCount: 4_294_967_296
            ))
        )
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        var attachmentMethodData: Data?
        var attachmentMethodError: NSError?
        service.attachImageLocation(
            try encoder.encode(reconciliation),
            readOnlyFileHandle: .standardInput
        ) { data, error in
            attachmentMethodData = data
            attachmentMethodError = error
        }
        #expect(attachmentMethodError == nil)
        let attachmentMethodResponse = try decoder.decode(
            DaemonXPCResponse.self,
            from: try #require(attachmentMethodData)
        )
        guard case .failure(let attachmentMethodFailure) = attachmentMethodResponse.result else {
            Issue.record("Expected the attachment method to reject a reconciliation payload")
            return
        }
        #expect(attachmentMethodFailure.code == "invalidRequestKind")

        var reconciliationMethodData: Data?
        var reconciliationMethodError: NSError?
        service.reconcileLibrarySourceObservation(
            try encoder.encode(attachment),
            readOnlyFileHandle: .standardInput
        ) { data, error in
            reconciliationMethodData = data
            reconciliationMethodError = error
        }
        #expect(reconciliationMethodError == nil)
        let reconciliationMethodResponse = try decoder.decode(
            DaemonXPCResponse.self,
            from: try #require(reconciliationMethodData)
        )
        guard case .failure(let reconciliationMethodFailure) = reconciliationMethodResponse.result else {
            Issue.record("Expected the reconciliation method to reject an attachment payload")
            return
        }
        #expect(reconciliationMethodFailure.code == "invalidRequestKind")

        var preparationMethodData: Data?
        var preparationMethodError: NSError?
        service.prepareReferencedImage(
            try encoder.encode(reconciliation),
            readOnlyFileHandle: .standardInput
        ) { data, error in
            preparationMethodData = data
            preparationMethodError = error
        }
        #expect(preparationMethodError == nil)
        let preparationMethodResponse = try decoder.decode(
            DaemonXPCResponse.self,
            from: try #require(preparationMethodData)
        )
        guard case .failure(let preparationMethodFailure) = preparationMethodResponse.result else {
            Issue.record("Expected the preparation method to reject a reconciliation payload")
            return
        }
        #expect(preparationMethodFailure.code == "invalidRequestKind")

        var preparationOnReconciliationMethodData: Data?
        var preparationOnReconciliationMethodError: NSError?
        service.reconcileLibrarySourceObservation(
            try encoder.encode(preparation),
            readOnlyFileHandle: .standardInput
        ) { data, error in
            preparationOnReconciliationMethodData = data
            preparationOnReconciliationMethodError = error
        }
        #expect(preparationOnReconciliationMethodError == nil)
        let preparationOnReconciliationMethodResponse = try decoder.decode(
            DaemonXPCResponse.self,
            from: try #require(preparationOnReconciliationMethodData)
        )
        guard case .failure(let preparationOnReconciliationMethodFailure) =
            preparationOnReconciliationMethodResponse.result else {
            Issue.record("Expected the reconciliation method to reject a preparation payload")
            return
        }
        #expect(preparationOnReconciliationMethodFailure.code == "invalidRequestKind")
    }

    private func reconciliationRequest() -> LibrarySourceObservationReconciliationRequest {
        LibrarySourceObservationReconciliationRequest(
            sourceID: sourceID,
            observationID: observationID,
            expectedSourceRevision: 8,
            bookmarkData: Data([0x01, 0x02, 0x03])
        )
    }

    private func reconciliationResult(
        commandID: UUID
    ) -> LibrarySourceObservationReconciliationResult {
        LibrarySourceObservationReconciliationResult(
            commandID: commandID,
            sourceID: sourceID,
            observationID: observationID,
            sourceRevision: 9,
            observationFingerprintSHA256: String(repeating: "a", count: 64),
            contentSHA256: String(repeating: "b", count: 64),
            verifiedByteCount: 4_294_967_296,
            verifiedAt: timestamp,
            disposition: .attached,
            canonicalImageID: imageID,
            imageLocationID: locationID,
            catalogRevision: 12
        )
    }

    private func exportedService() -> DaemonXPCExportedService {
        DaemonXPCExportedService(
            identity: .init(
                processIdentifier: 42,
                effectiveUserIdentifier: 501,
                connectionGeneration: UUID(uuidString: "B2000000-0000-0000-0000-000000000010")!
            ),
            admissionController: XPCWorkAdmissionController(),
            handler: { request, _ in
                .failure(
                    for: request,
                    error: ServiceErrorDTO(code: "unexpectedDispatch", message: "Unexpected dispatch")
                )
            },
            importHandler: { request, _, _ in
                .failure(
                    for: request,
                    error: ServiceErrorDTO(code: "unexpectedDispatch", message: "Unexpected dispatch")
                )
            }
        )
    }
}
