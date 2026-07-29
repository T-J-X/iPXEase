import Testing
@testable import PXEServiceKit

@Suite("Exact Secure Boot qualification evidence")
struct SecureBootQualificationTests {
    @Test("retained Ubuntu qualification binds the exact shim, kernel, and unsigned initrd truth")
    func exactUbuntuEvidence() throws {
        let qualification = SecureBootMediaQualificationCatalog.ubuntu24044Desktop
        try qualification.validate()

        #expect(qualification.activationState == .actionRequired)
        #expect(qualification.bootstrapQualificationID == SecureBootBootstrapProvenance.bundledIPXE200.qualificationID)
        #expect(qualification.payloads.first(where: { $0.role == .distributionShim })?.authenticodeDigestSHA256 != nil)
        #expect(qualification.payloads.first(where: { $0.role == .kernel })?.authenticodeDigestSHA256 != nil)
        #expect(qualification.payloads.first(where: { $0.role == .initrd })?.authenticodeDigestSHA256 == nil)

        let assets = qualification.payloads.map {
            ExtractedAssetIntegrityRecord(
                relativePath: $0.relativePath,
                byteCount: $0.byteCount,
                sha256: $0.fileSHA256
            )
        }
        #expect(qualification.matches(
            isoSHA256: qualification.isoSHA256,
            isoByteCount: qualification.isoByteCount,
            extractedAssets: assets
        ))

        var changed = assets
        changed[0].sha256 = String(repeating: "0", count: 64)
        #expect(!qualification.matches(
            isoSHA256: qualification.isoSHA256,
            isoByteCount: qualification.isoByteCount,
            extractedAssets: changed
        ))
    }
}
