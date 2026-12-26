import Foundation
import PXECore
import PXEServiceKit

/// Unsaved operator review intent only. URLs and receipt IDs are not authority;
/// the current native service re-materializes and verifies the exact closure.
struct StudioExtractedDriverPackageSelection: Sendable {
    let source: WindowsDriverExtractedSourceReview
    let infRelativePath: String
    let preparedDirectoryURL: URL

    /// The importer seals the bytes it actually observed. Equality with this
    /// signed, selected closure is a separate check before inventory or draft use.
    func validateImportedManifest(_ manifest: WindowsDriverPayloadManifest) throws {
        let packages = source.result.inventory.packages.filter { $0.inf.relativePath == infRelativePath }
        guard packages.count == 1 else { throw WindowsServicingError.sourceChanged }
        let package = packages[0]
        let expected = [package.inf, package.catalog] + package.payload
        let parent = (infRelativePath as NSString).deletingLastPathComponent
        guard expected.allSatisfy({ ($0.relativePath as NSString).deletingLastPathComponent == parent }) else {
            throw WindowsServicingError.sourceChanged
        }
        let files = expected.map { WindowsDriverPayloadFile(filename: ($0.relativePath as NSString).lastPathComponent,
            byteCount: $0.byteCount, sha256: $0.sha256) }
        guard Set(files.map(\.filename)).count == files.count,
              Set(manifest.files.map(\.filename)).count == manifest.files.count,
              manifest.infFilename == (infRelativePath as NSString).lastPathComponent,
              manifest.files.sorted(by: { $0.filename < $1.filename }) == files.sorted(by: { $0.filename < $1.filename }) else {
            throw WindowsServicingError.sourceChanged
        }
    }

    static func matches(_ first: WindowsDriverExtractedSourceReview, _ second: WindowsDriverExtractedSourceReview) -> Bool {
        first.id == second.id && first.request == second.request && first.result == second.result
            && first.receiptSHA256 == second.receiptSHA256 && first.workerPublicKeySHA256 == second.workerPublicKeySHA256
    }
}

struct StudioExtractedDriverPackageHandoff: Identifiable, Sendable {
    let id: UUID = UUID()
    let selection: StudioExtractedDriverPackageSelection
    let savedProfile: StudioBootProfile
    let image: StudioBootImage

    func matchesCurrentBindings(snapshot: StudioSnapshot, draft: BootProfile? = nil) -> Bool {
        guard snapshot.profiles.first(where: { $0.id == savedProfile.id }) == savedProfile,
              snapshot.images.first(where: { $0.id == image.id }) == image,
              savedProfile.imageID == image.id, image.family == .windows else { return false }
        if let draft {
            return draft.id == savedProfile.id && draft.revision == savedProfile.revision && draft.imageID == image.id
        }
        return true
    }
}

/// Capture the actual editable inputs once; repeated materialization may assign
/// fresh UUIDs to new asset paths. Preserve the admitted assets when attaching.
struct StudioExtractedDriverPackageDraftIdentity: Hashable, Sendable {
    let profile: BootProfile
    let image: StudioBootImage?
    let argumentsText: String
    let customScriptDraftEnabled: Bool
    let customScriptText: String
    let customization: BootInstallCustomizationProfile
    let assetPathsText: String
    let driverSourceText: String
    let windowsPasswordRequested: Bool

    func materialized(at date: Date) throws -> BootProfile {
        try StudioProfileDraftRules.profileForPersistence(profile, image: image, argumentsText: argumentsText,
            customScriptDraftEnabled: customScriptDraftEnabled, customScriptText: customScriptText,
            customization: customization, assetPathsText: assetPathsText, driverSourceText: driverSourceText,
            windowsPasswordRequested: windowsPasswordRequested, updatedAt: date)
    }
}
