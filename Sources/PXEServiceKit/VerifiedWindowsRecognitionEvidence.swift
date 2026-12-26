import Darwin
import Foundation
import PXECore

/// The only catalog-to-recognition bridge. The caller retains the read-only
/// descriptor and must recheck catalog revision, permission and the source
/// path after extraction and physical inference. No mount, publication,
/// catalog mutation or model invocation is performed here.
enum VerifiedWindowsRecognitionEvidence {
    static func extract(
        from handle: FileHandle, filename: String, image: ManagedBootImage,
        verification: ReadOnlyISODescriptorVerifier.Verification
    ) throws -> ISOEvidenceBundle {
        try Task.checkCancellation()
        try validateDescriptor(handle, verification: verification)
        let inspection = try facts(for: image, verification: verification)
        var bundle: ISOEvidenceBundle
        do {
            bundle = try ISOEvidenceBundleExtractor.extract(
                from: handle, filename: filename, byteCount: verification.byteCount
            )
        } catch ISOEvidenceBundleExtractor.ExtractionError.notISO9660 {
            guard inspection != nil,
                  try ISOEvidenceBundleExtractor.hasUDFVolumeRecognitionSequence(
                    from: handle, byteCount: verification.byteCount
                  ) else {
                throw ISOEvidenceBundleExtractor.ExtractionError.notISO9660
            }
            // This is a UDF recognition view, not invented ISO9660 paths,
            // loader markers or firmware support. WIM facts stand separately.
            bundle = ISOEvidenceBundle(filename: filename, volumeLabel: "", iso9660: false,
                elTorito: .init(bios: false, uefi: false), efiFiles: [],
                interestingFiles: [:], observedStrings: [])
        }
        bundle.windowsInspection = inspection
        try Task.checkCancellation()
        try validateDescriptor(handle, verification: verification)
        return bundle
    }

    private static func facts(
        for image: ManagedBootImage,
        verification: ReadOnlyISODescriptorVerifier.Verification
    ) throws -> ISOEvidenceBundle.WindowsInspectionEvidence? {
        guard verification.sha256 == image.sha256, verification.sha256 != nil,
              verification.byteCount == image.byteCount else {
            throw ServiceError.invalidConfiguration("The verified ISO no longer matches the selected image. Refresh and try again.")
        }
        // Historical qualifications keep their existing parser evidence. They
        // do not silently acquire generic inspected-source or boot-version facts.
        guard image.classification.windowsMedia?.inspectedSource != nil else { return nil }
        guard let qualification = WindowsMediaQualificationResolver.resolve(
            image: image, historicalQualifications: []
        ), let source = qualification.metadata.inspectedSource else {
            throw ServiceError.invalidConfiguration("The Windows inspection no longer matches this ISO. Recheck the image before optional AI identification.")
        }
        let metadata = qualification.metadata
        let result = ISOEvidenceBundle.WindowsInspectionEvidence(
            sourceSHA256: source.isoSHA256, sourceByteCount: source.isoByteCount,
            inspectionSHA256: source.inspectionSHA256, architecture: .x86_64,
            installBuild: metadata.build, installServicingBuild: metadata.servicingBuild,
            setupBuild: metadata.bootBuild, setupServicingBuild: metadata.bootServicingBuild,
            bootIndex: metadata.bootIndex, language: metadata.language,
            editionCount: metadata.editions.count, editions: metadata.editions
        )
        guard result.isBounded else {
            throw ServiceError.invalidConfiguration("The Windows inspection facts exceed the limits for optional AI identification.")
        }
        return result
    }

    private static func validateDescriptor(
        _ handle: FileHandle, verification: ReadOnlyISODescriptorVerifier.Verification
    ) throws {
        let descriptor = handle.fileDescriptor
        let flags = fcntl(descriptor, F_GETFL)
        guard flags >= 0, flags & O_ACCMODE == O_RDONLY,
              try ReadOnlyISODescriptorVerifier.seal(descriptor: descriptor,
                  failureMessage: "The selected ISO is no longer readable.") == verification.seal,
              verification.seal.byteCount == verification.byteCount else {
            throw ServiceError.invalidConfiguration("The selected ISO changed during optional AI identification. Verify it and try again.")
        }
    }
}
