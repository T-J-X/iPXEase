import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Automatic Windows capture authority")
struct DaemonAutomaticWindowsCaptureTests {
    @Test("only an exact unbound authenticated Windows capture enters automatic mode")
    func admitsExactAutomaticCapture() throws {
        let fixture = Fixture()
        let scope = try #require(try fixture.scope())
        #expect(scope.imageID == fixture.image.id)
        #expect(scope.profileID == fixture.profile.id)
        #expect(scope.firmware == .uefiX64)
        #expect(scope.matches(profile: fixture.profile, image: fixture.image))
        #expect(try DaemonAutomaticWindowsCaptureScope(
            capture: nil, sourceMode: .authenticatedSession,
            catalog: fixture.catalog, profiles: [fixture.profile]
        ) == nil)
    }

    @Test("bound captures and local-source captures retain their previous start path")
    func preservesExistingCaptureModes() throws {
        let fixture = Fixture()
        var bound = fixture.capture
        bound.clientBinding = "001122334455"
        #expect(try fixture.scope(capture: bound) == nil)
        #expect(try fixture.scope(sourceMode: .notRequired) == nil)
        #expect(try fixture.scope(sourceMode: .guestLabNonQualifying) == nil)
    }

    @Test("automatic capture refuses absent, disabled or mismatched profiles")
    func refusesInvalidProfileAuthority() throws {
        let fixture = Fixture()
        var capture = fixture.capture
        capture.profileID = nil
        #expect(throws: ServiceError.self) { try fixture.scope(capture: capture) }
        var profile = fixture.profile
        profile.isEnabled = false
        #expect(throws: ServiceError.self) { try fixture.scope(profile: profile) }
        profile = fixture.profile
        profile.imageID = UUID()
        #expect(throws: ServiceError.self) { try fixture.scope(profile: profile) }
        profile = fixture.profile
        profile.allowedFirmware = [.legacyBIOS]
        #expect(throws: ServiceError.self) { try fixture.scope(profile: profile) }
        profile = fixture.profile
        profile.windowsSMBMode = .notRequired
        #expect(throws: ServiceError.self) { try fixture.scope(profile: profile) }
    }

    @Test("the test binds a verified media fingerprint before advertising any menu")
    func requiresVerifiedMediaIdentity() throws {
        let fixture = Fixture()
        var image = fixture.image
        image.sha256 = nil
        #expect(throws: ServiceError.self) { try fixture.scope(image: image) }
        image = fixture.image
        image.sha256 = String(repeating: "A", count: 64)
        #expect(throws: ServiceError.self) { try fixture.scope(image: image) }
        image = fixture.image
        image.byteCount = 0
        #expect(throws: ServiceError.self) { try fixture.scope(image: image) }
    }

    @Test("a changed or unrelated profile cannot reuse hardware-test authority")
    func rejectsProfileDrift() throws {
        let fixture = Fixture()
        let scope = try #require(try fixture.scope())
        var profile = fixture.profile
        profile.id = UUID()
        #expect(!scope.matches(profile: profile, image: fixture.image))
        profile = fixture.profile
        profile.revision += 1
        #expect(!scope.matches(profile: profile, image: fixture.image))
        profile = fixture.profile
        profile.isEnabled = false
        #expect(!scope.matches(profile: profile, image: fixture.image))
        profile = fixture.profile
        profile.windowsSMBMode = .notRequired
        #expect(!scope.matches(profile: profile, image: fixture.image))
    }

    @Test("replaced or changed source media invalidates the scoped preparation")
    func rejectsMediaDrift() throws {
        let fixture = Fixture()
        let scope = try #require(try fixture.scope())
        var image = fixture.image
        image.sha256 = String(repeating: "b", count: 64)
        #expect(!scope.matches(profile: fixture.profile, image: image))
        image = fixture.image
        image.byteCount += 1
        #expect(!scope.matches(profile: fixture.profile, image: image))
        #expect(!scope.matches(profile: fixture.profile, image: Fixture().image))
    }

    private struct Fixture {
        let image: ManagedBootImage
        let profile: BootProfile
        var catalog: ImageCatalog { ImageCatalog(revision: 1, images: [image]) }
        var capture: DaemonQualificationCapturePayload {
            DaemonQualificationCapturePayload(
                imageID: image.id, firmware: .uefiX64, durationSeconds: 120,
                profileID: profile.id, windowsSMBMode: .authenticatedSession
            )
        }

        init() {
            let id = UUID()
            // Metadata only. This does not install an ISO or assert hardware
            // qualification for these bytes.
            let qualification = WindowsMediaQualification(
                isoSHA256: String(repeating: "a", count: 64), isoByteCount: 1_024,
                displayName: "Windows scope fixture",
                metadata: WindowsMediaMetadata(
                    qualificationID: "metadata-scope-fixture", build: 26_100,
                    servicingBuild: 1, language: "en-US", bootIndex: 2,
                    editions: ["Windows scope fixture"]
                ), requiredFiles: []
            )
            image = ManagedBootImage(
                id: id, originalFilename: "scope-fixture.iso", storedFilename: "\(id.uuidString).iso",
                byteCount: qualification.isoByteCount, sha256: qualification.isoSHA256,
                importedAt: Date(timeIntervalSince1970: 1_700_000_000),
                classification: qualification.classification(), state: .ready
            )
            profile = BootProfile(
                name: "Exact hardware test", imageID: id,
                allowedFirmware: [.legacyBIOS, .uefiX64]
            )
        }

        func scope(
            capture: DaemonQualificationCapturePayload? = nil,
            sourceMode: WindowsSMBProfileMode = .authenticatedSession,
            image: ManagedBootImage? = nil,
            profile: BootProfile? = nil
        ) throws -> DaemonAutomaticWindowsCaptureScope? {
            try DaemonAutomaticWindowsCaptureScope(
                capture: capture ?? self.capture, sourceMode: sourceMode,
                catalog: ImageCatalog(revision: 1, images: [image ?? self.image]),
                profiles: [profile ?? self.profile]
            )
        }
    }
}
