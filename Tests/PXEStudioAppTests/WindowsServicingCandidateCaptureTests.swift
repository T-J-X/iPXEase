import Foundation
import PXECore
import Testing
@testable import PXEServiceKit
@testable import PXEStudioApp

@Suite("Exact Windows derivative capture admission", .serialized)
@MainActor
struct WindowsServicingCandidateCaptureTests {
    @Test("ordinary capture construction and parser leave the derivative absent")
    func ordinaryRequestCompatibility() throws {
        let imageID = UUID()
        let profileID = UUID()
        let request = QualificationCaptureLaunchRequest(
            imageID: imageID, profileID: profileID, firmware: .uefiX64,
            configuration: configuration, durationSeconds: 60,
            windowsSMBMode: .authenticatedSession, clientBinding: nil,
            startupStabilizationSeconds: 0, outerPreflightApprovalFile: nil
        )
        #expect(request.windowsServicingDerivative == nil)
        let parsed = try #require(QualificationCaptureLaunchRequest.parse(arguments: [
            "IPXease", "-PXEaseQualificationCapture", imageID.uuidString, "uefi",
            configuration.interfaceName, configuration.address, "9090", "60", profileID.uuidString,
        ]))
        #expect(parsed.windowsServicingDerivative == nil)
        #expect(parsed.imageID == imageID)
        #expect(parsed.profileID == profileID)
    }

    @Test("explicit derivative requests retain exact output and receipt selection")
    func derivativeRequestIdentity() {
        let reference = WindowsServicingQualificationCandidateReference(
            id: UUID(), expectedOutputSHA256: String(repeating: "d", count: 64),
            expectedReceiptSHA256: String(repeating: "e", count: 64)
        )
        let request = QualificationCaptureLaunchRequest(
            imageID: UUID(), profileID: UUID(), firmware: .uefiX64,
            configuration: configuration, durationSeconds: 60,
            windowsSMBMode: .authenticatedSession, clientBinding: nil,
            startupStabilizationSeconds: 0, outerPreflightApprovalFile: nil,
            windowsServicingDerivative: reference
        )
        #expect(request.windowsServicingDerivative == reference)
        #expect(request.firmware == .uefiX64)
        #expect(request.clientBinding == nil)
        #expect(request.windowsSMBMode == .authenticatedSession)
    }

    @Test("retained facades cannot silently route a derivative into ordinary capture")
    func unavailableFacadeDefault() async {
        let service = StudioServiceStub()
        let reference = WindowsServicingQualificationCandidateReference(
            id: UUID(), expectedOutputSHA256: String(repeating: "d", count: 64),
            expectedReceiptSHA256: String(repeating: "e", count: 64)
        )
        await #expect(throws: ServiceError.self) {
            try await service.startWindowsServicingQualificationCapture(
                configuration: configuration, imageID: UUID(), profileID: UUID(),
                reference: reference, durationSeconds: 60
            )
        }
        #expect(service.startQualificationCaptureCalls == 0)
        #expect(service.startCalls == 0)
        #expect(service.upsertProfileCalls.isEmpty)
    }

    enum StaleFact: CaseIterable, Equatable, Sendable {
        case missingImage, missingProfile, changedImageDigest, changedImageSize
        case changedProfileRevision, changedProfileImage, invalidCandidateID, invalidReceipt
        case expiredHardware, tooLittleHardwareTime, excessiveHardwareLifetime
    }

    @Test("stale decoded records reject before any profile, inference or capture call", arguments: StaleFact.allCases)
    func staleCandidateCannotStart(_ stale: StaleFact) throws {
        let fixture = try Fixture(stale: stale)
        let availability = fixture.model.windowsServicingCandidateQualificationAvailability(fixture.candidate)
        #expect(!availability.isEnabled)
        #expect(!fixture.model.startWindowsServicingCandidateQualification(fixture.candidate))
        #expect(fixture.model.presentedError != nil)
        #expect(fixture.model.activeOperations.isEmpty)
        #expect(fixture.service.startQualificationCaptureCalls == 0)
        #expect(fixture.service.startCalls == 0)
        #expect(fixture.service.upsertProfileCalls.isEmpty)
        #expect(fixture.service.gemmaImageIdentificationRequests.isEmpty)
    }

    @Test("changed output or receipt references fail the actual pre-start facts validator")
    func staleReferenceCannotBind() throws {
        let fixture = try Fixture()
        for reference in [
            WindowsServicingQualificationCandidateReference(id: UUID(), expectedOutputSHA256: fixture.candidate.output.sha256,
                                                          expectedReceiptSHA256: fixture.candidate.receiptSHA256),
            WindowsServicingQualificationCandidateReference(id: fixture.candidate.id, expectedOutputSHA256: String(repeating: "f", count: 64),
                                                          expectedReceiptSHA256: fixture.candidate.receiptSHA256),
            WindowsServicingQualificationCandidateReference(id: fixture.candidate.id, expectedOutputSHA256: fixture.candidate.output.sha256,
                                                          expectedReceiptSHA256: String(repeating: "f", count: 64)),
        ] {
            #expect(throws: WindowsServicingError.invalidSelection) {
                try fixture.model.windowsServicingCandidateCaptureFacts(fixture.candidate, reference: reference)
            }
        }
        #expect(fixture.service.startCalls == 0)
        #expect(fixture.service.startQualificationCaptureCalls == 0)
    }

    @Test("fresh facts cap the duration and still reuse the explicit Stop-first PC gate")
    func freshCandidatePreservesPCPrerequisites() throws {
        let fixture = try Fixture()
        let facts = try fixture.model.windowsServicingCandidateCaptureFacts(fixture.candidate)
        #expect(facts.binding.candidateID == fixture.candidate.id)
        #expect((5...120).contains(facts.remainingSeconds))
        #expect(facts.remainingSeconds <= QualificationCaptureLaunchRequest.maximumDurationSeconds)
        fixture.model.snapshot.phase = .online
        let availability = fixture.model.windowsServicingCandidateQualificationAvailability(fixture.candidate)
        #expect(!availability.isEnabled)
        #expect(availability.help.contains("Stop the current server"))
        #expect(!fixture.model.startWindowsServicingCandidateQualification(fixture.candidate))
        #expect(fixture.service.startQualificationCaptureCalls == 0)
        #expect(fixture.service.startCalls == 0)
    }

    private var configuration: StudioServerConfiguration {
        .init(interfaceName: "en7", address: "192.0.2.10", httpPort: 9090, proxyModeOnly: true)
    }

    @MainActor
    private struct Fixture {
        let service: StudioServiceStub
        let model: StudioAppModel
        let candidate: WindowsServicingCandidateReview

        init(stale: StaleFact? = nil) throws {
            let imageID = UUID(), profileID = UUID(), jobID = UUID()
            let sourceSHA = String(repeating: "a", count: 64)
            let inputSHA = String(repeating: "b", count: 64)
            let outputSHA = String(repeating: "d", count: 64)
            let now = Int64(Date().timeIntervalSince1970)
            var scope = WindowsServicingScope(
                imageID: imageID, profileID: profileID, catalogRevision: 42, generationID: UUID(),
                hardwareEvidenceSHA256: String(repeating: "c", count: 64),
                sourceImageSHA256: sourceSHA, sourceImageByteCount: 1_024,
                sourceProfileRevision: 3, hardwareEvidenceReviewedAt: now - 60,
                hardwareEvidenceExpiresAt: now + 120,
                target: .init(architecture: .x86_64, operatingSystem: "Windows 11 fixture", hardwareIDs: ["PCI\\VEN_8086&DEV_1234"])
            )
            switch stale {
            case .expiredHardware: scope.hardwareEvidenceExpiresAt = now - 1
            case .tooLittleHardwareTime: scope.hardwareEvidenceExpiresAt = now + 4
            case .excessiveHardwareLifetime: scope.hardwareEvidenceExpiresAt = Int64.max
            default: break
            }
            let target = WindowsServicingWIMTarget(index: 2, architecture: .x86_64, build: 26_100, servicingBuild: 1,
                                                  edition: "WindowsPE", imageName: "Fixture Setup", installationType: "WindowsPE")
            let manifest = WindowsServicingManifest(jobID: jobID, scope: scope,
                input: .init(relativePath: "input.wim", byteCount: 128, sha256: inputSHA), target: target, packages: [])
            let output = WindowsServicingFile(relativePath: "derived.wim", byteCount: 256, sha256: outputSHA)
            let receipt = WindowsServicingWorkerResult(
                challenge: .init(jobID: jobID, nonce: UUID(), manifestSHA256: try WindowsServicingEncoding.digest(manifest)),
                contextSHA256: String(repeating: "e", count: 64), inputSHA256Before: inputSHA, inputSHA256After: inputSHA,
                output: output, target: target, signers: [], installedDrivers: [], logs: []
            )
            let payload = try WindowsServicingEncoding.data(receipt)
            // Structurally consistent inert facts only: no signature trust,
            // actual worker, image file or qualification authority is created.
            candidate = WindowsServicingCandidateReview(
                id: stale == .invalidCandidateID ? UUID() : jobID, manifest: manifest,
                receipt: receipt, output: output,
                receiptSHA256: stale == .invalidReceipt ? String(repeating: "f", count: 64) : WindowsServicingEncoding.sha256(payload),
                workerPublicKeySHA256: String(repeating: "e", count: 64), workerResultPayload: payload,
                workerResultSignature: Data(), workerContextPayload: Data(), workerContextSignature: Data()
            )
            var snapshot = StudioSnapshot.empty
            snapshot.phase = .offline
            snapshot.images = [.init(id: imageID, name: "Synthetic Windows", release: "fixture", family: .windows,
                architecture: "x86_64", sizeBytes: 1_024, readiness: .ready, secureBoot: false,
                supportedFirmware: [.uefiX64], checksum: sourceSHA, importedAt: Date(), note: nil, edition: "Fixture")]
            snapshot.profiles = [.init(id: profileID, name: "Attended fixture", subtitle: "Inert", imageID: imageID,
                isEnabled: true, isDefault: false, timeoutSeconds: 30, firmware: "UEFI x64", allowedFirmware: [.uefiX64],
                installMode: .manual, windowsSMBMode: .authenticatedSession, revision: 3)]
            switch stale {
            case .missingImage: snapshot.images = []
            case .missingProfile: snapshot.profiles = []
            case .changedImageDigest: snapshot.images[0].checksum = String(repeating: "f", count: 64)
            case .changedImageSize: snapshot.images[0].sizeBytes += 1
            case .changedProfileRevision: snapshot.profiles[0].revision += 1
            case .changedProfileImage: snapshot.profiles[0].imageID = nil
            default: break
            }
            service = StudioServiceStub()
            service.initialSnapshot = snapshot
            model = StudioAppModel(service: service, interfaceDiscovery: { [] })
        }
    }
}
