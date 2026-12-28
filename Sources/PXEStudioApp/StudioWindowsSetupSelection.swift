import Foundation
import PXECore

/// A menu action only changes the selected field in the current draft.
/// The source is a presentation snapshot and grants no publication authority.
struct StudioWindowsSetupSelection: Sendable {
    struct Source: Equatable, Sendable {
        let imageID: UUID
        let checksum: String
        let byteCount: Int64
        let editions: [String]
        let language: String?

        init?(imageID: UUID, checksum: String, byteCount: Int64, metadata: [String: String]) {
            guard byteCount > 0, checksum.utf8.count == 64,
                  checksum.wholeMatch(of: #/[a-fA-F0-9]{64}/#) != nil else { return nil }
            self.imageID = imageID
            self.checksum = checksum
            self.byteCount = byteCount
            editions = WindowsSetupEditions.names(in: metadata) ?? []
            language = Self.inspectedLanguage(metadata["windows.language"])
        }

        static func == (lhs: Source, rhs: Source) -> Bool {
            // Setup receives the inspected bytes. Swift String equality
            // also accepts canonically equivalent spellings.
            lhs.imageID == rhs.imageID && lhs.checksum == rhs.checksum
                && lhs.byteCount == rhs.byteCount && lhs.language == rhs.language
                && lhs.editions.elementsEqual(rhs.editions) { $0.utf8.elementsEqual($1.utf8) }
        }

        static func inspectedLanguage(_ text: String?) -> String? {
            guard let text, text.utf8.count <= 32,
                  text.wholeMatch(of: #/[A-Za-z]{2,8}(?:-[A-Za-z0-9]{1,8})*/#) != nil else { return nil }
            return text
        }
    }

    enum Choice: Sendable {
        case edition(Int)
        case displayLanguage
    }

    let source: Source
    private let profileID: UUID
    private let mode: BootInstallMode
    private let expectedName: [UInt8]?
    private let expectedLanguage: [UInt8]?

    init?(source: Source?, profile: BootProfile) {
        guard let source, source.imageID == profile.imageID else { return nil }
        self.source = source
        profileID = profile.id
        mode = profile.installMode
        switch profile.unattendedPayload {
        case .windowsUnattend(let settings):
            expectedName = Array(settings.imageName.utf8)
            expectedLanguage = Array(settings.uiLanguage.utf8)
        case nil:
            expectedName = nil
            expectedLanguage = nil
        default:
            return nil
        }
    }

    /// Resolve the index against the same ordered facts at click time.
    /// Preserve unrelated edits made while a menu was open.
    func apply(
        _ choice: Choice,
        to draft: inout BootProfile,
        current: Source?,
        defaults: () -> WindowsUnattendConfiguration
    ) -> Bool {
        guard let current, current == source, draft.id == profileID,
              draft.installMode == mode,
              let latest = Self(source: current, profile: draft) else { return false }
        let existing: WindowsUnattendConfiguration?
        if case .windowsUnattend(let settings) = draft.unattendedPayload {
            existing = settings
        } else {
            existing = nil
        }
        var settings: WindowsUnattendConfiguration
        switch choice {
        case .edition(let index):
            guard mode == .automated, latest.expectedName == expectedName,
                  current.editions.indices.contains(index),
                  !current.editions[index].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { return false }
            settings = existing ?? defaults()
            settings.imageName = current.editions[index]
        case .displayLanguage:
            guard let language = current.language, latest.expectedLanguage == expectedLanguage else {
                return false
            }
            settings = existing ?? defaults()
            settings.uiLanguage = language
        }
        draft.unattendedPayload = .windowsUnattend(settings)
        return true
    }
}
