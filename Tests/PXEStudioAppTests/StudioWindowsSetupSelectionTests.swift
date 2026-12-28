import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Windows Setup draft selections")
struct StudioWindowsSetupSelectionTests {
    typealias Selection = StudioWindowsSetupSelection
    let imageID = UUID()
    let names = ["Windows 11 Home", "Windows 11 Pro, Éducation", "Windows 11 Pro"]
    let hash = String(repeating: "a", count: 64)

    private func source(
        imageID: UUID? = nil, hash: String? = nil, bytes: Int64 = 1024,
        editions: [String]? = nil, language: String = "fr-FR"
    ) throws -> Selection.Source {
        var metadata = ["windows.language": language]
        WindowsSetupEditions.record(editions ?? names, in: &metadata)
        return try #require(Selection.Source(
            imageID: imageID ?? self.imageID, checksum: hash ?? self.hash, byteCount: bytes, metadata: metadata
        ))
    }

    private func settings() -> WindowsUnattendConfiguration {
        .init(
            locale: "en-GB", inputLocale: "0809:00000809", systemLocale: "en-GB", userLocale: "en-GB",
            uiLanguage: "en-GB", timezone: "GMT Standard Time", computerName: "LAB-X64",
            storageIntent: .keepPartitionsIfPossible, targetDiskID: 3, targetPartitionID: 6,
            imageName: "Windows 11 Home (3 editions)", localAccountUsername: "Lab",
            localAccountPassword: "", autoLogon: false, firstLogonCommands: ["fixture"]
        )
    }

    private func profile(_ mode: BootInstallMode = .automated) -> BootProfile {
        .init(
            name: "Draft", imageID: imageID, isEnabled: false, timeoutSeconds: 19,
            installMode: mode, unattendedPayload: .windowsUnattend(settings())
        )
    }

    @Test("Explicit edition and language choices preserve every unrelated draft field")
    func preservesOtherFields() throws {
        let image = try source()
        var draft = profile()
        let selection = try #require(Selection(source: image, profile: draft))
        var edited = settings()
        edited.localAccountUsername = "New operator"
        edited.hideWirelessSetupInOOBE.toggle()
        draft.unattendedPayload = .windowsUnattend(edited)
        var expected = draft
        #expect(selection.apply(.edition(1), to: &draft, current: image, defaults: settings))
        edited.imageName = names[1]
        expected.unattendedPayload = .windowsUnattend(edited)
        #expect(draft == expected)

        #expect(selection.apply(.displayLanguage, to: &draft, current: image, defaults: settings))
        edited.uiLanguage = "fr-FR"
        expected.unattendedPayload = .windowsUnattend(edited)
        #expect(draft == expected)
        #expect(try JSONDecoder().decode(BootProfile.self, from: JSONEncoder().encode(draft)) == expected)
    }

    @Test("Manual Setup keeps its edition interactive and can use the inspected display language")
    func manualLanguage() throws {
        let image = try source()
        var draft = profile(.manual)
        let selection = try #require(Selection(source: image, profile: draft))
        var expected = draft
        #expect(!selection.apply(.edition(1), to: &draft, current: image, defaults: settings))
        #expect(draft == expected)
        #expect(selection.apply(.displayLanguage, to: &draft, current: image, defaults: settings))
        var updated = settings()
        updated.uiLanguage = "fr-FR"
        expected.unattendedPayload = .windowsUnattend(updated)
        #expect(draft == expected)
    }

    @Test("Expiry, replacement, reinspection and invalid menu indices leave the draft alone")
    func rejectsStaleImage() throws {
        let image = try source()
        var draft = profile()
        let before = draft
        let selection = try #require(Selection(source: image, profile: draft))
        let replacements: [Selection.Source?] = [
            nil, try source(imageID: UUID()), try source(bytes: 1025),
            try source(hash: String(repeating: "b", count: 64)),
            try source(editions: Array(names.reversed())), try source(language: "en-US")
        ]
        for current in replacements {
            #expect(!selection.apply(.edition(0), to: &draft, current: current, defaults: settings))
            #expect(!selection.apply(.displayLanguage, to: &draft, current: current, defaults: settings))
            #expect(draft == before)
        }
        for index in [-1, names.count, Int.max] {
            #expect(!selection.apply(.edition(index), to: &draft, current: image, defaults: settings))
            #expect(draft == before)
        }
    }

    @Test("An open menu cannot replace a newer edit, a different draft or a different payload")
    func rejectsNewerDraft() throws {
        let image = try source()
        let original = profile()
        let selection = try #require(Selection(source: image, profile: original))
        var changed = settings()
        changed.imageName = names[2]
        changed.uiLanguage = "de-DE"
        for change in 0..<6 {
            var draft = original
            switch change {
            case 0: draft.installMode = .manual
            case 1: draft.imageID = UUID()
            case 2: draft = profile()
            case 3: draft.unattendedPayload = .windowsUnattend(changed)
            case 4: draft.unattendedPayload = .ubuntuNoCloud(.init())
            default: draft.unattendedPayload = nil
            }
            let before = draft
            #expect(!selection.apply(.edition(1), to: &draft, current: image, defaults: settings))
            #expect(!selection.apply(.displayLanguage, to: &draft, current: image, defaults: settings))
            #expect(draft == before)
        }
    }

    @Test("An open menu cannot accept byte changes that look identical in Unicode")
    func exactNameBytes() throws {
        let composed = "Éducation"
        let decomposed = "E\u{301}ducation"
        #expect(composed == decomposed)
        #expect(!composed.utf8.elementsEqual(decomposed.utf8))
        let image = try source(editions: [composed, "Home"])
        let changedImage = try source(editions: [decomposed, "Home"])
        var draft = profile()
        var saved = settings()
        saved.imageName = composed
        draft.unattendedPayload = .windowsUnattend(saved)
        let selection = try #require(Selection(source: image, profile: draft))
        #expect(!selection.apply(.edition(1), to: &draft, current: changedImage, defaults: settings))

        saved.imageName = decomposed
        draft.unattendedPayload = .windowsUnattend(saved)
        #expect(!selection.apply(.edition(1), to: &draft, current: image, defaults: settings))
        guard case .windowsUnattend(let current) = draft.unattendedPayload else {
            Issue.record("The operator's current Windows settings must survive")
            return
        }
        #expect(current.imageName.utf8.elementsEqual(decomposed.utf8))
    }

    @Test("A legacy display list is never split and valid language evidence stays usable")
    func independentEvidence() throws {
        let metadata = ["windows.editions": names.joined(separator: ", "), "windows.language": "zh-Hant-TW"]
        let image = try #require(Selection.Source(imageID: imageID, checksum: hash, byteCount: 1024, metadata: metadata))
        var draft = profile()
        draft.unattendedPayload = nil
        let selection = try #require(Selection(source: image, profile: draft))
        #expect(image.editions.isEmpty)
        #expect(!selection.apply(.edition(0), to: &draft, current: image, defaults: settings))
        #expect(draft.unattendedPayload == nil)
        #expect(selection.apply(.displayLanguage, to: &draft, current: image, defaults: settings))
        var expected = settings()
        expected.uiLanguage = "zh-Hant-TW"
        #expect(draft.unattendedPayload == .windowsUnattend(expected))
        for language in ["", "en US", "en--US", "a-GB", "en-US\n", "en-123456789", String(repeating: "x", count: 33)] {
            let invalid = try source(language: language)
            let choices = try #require(Selection(source: invalid, profile: draft))
            let before = draft
            #expect(!choices.apply(.displayLanguage, to: &draft, current: invalid, defaults: settings))
            #expect(draft == before)
            #expect(invalid.editions == names)
        }
        #expect(Selection.Source(imageID: imageID, checksum: "", byteCount: 1, metadata: metadata) == nil)
        #expect(Selection.Source(imageID: imageID, checksum: hash, byteCount: 0, metadata: metadata) == nil)
        #expect(Selection(source: nil, profile: draft) == nil)
    }
}
