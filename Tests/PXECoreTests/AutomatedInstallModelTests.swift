import Foundation
import Testing
@testable import PXECore

@Suite("Automated-install profile foundation")
struct AutomatedInstallModelTests {
    @Test("bundled Ubuntu unattended reference is exact and payload-free")
    func bundledUbuntuReference() throws {
        let reference = try RecipePackManifest.builtInUbuntuAutomatedInstallReference()
        let expectedVersion = RecipePackManifest.builtInCore.version

        #expect(reference.adapter == .ubuntuAutoinstall)
        #expect(reference.recipePack.packID == "org.pxestudio.core")
        #expect(reference.recipePack.version == expectedVersion)
        #expect(reference.bundleAsset.relativePath.rawValue == "automation/ubuntu/autoinstall.user-data")
        #expect(reference.bundleAsset.byteCount == 802)
        #expect(reference.bundleAsset.sha256 == "d53f74e08551a4cf99a371784be791790a382da55ae13b291956a1ec2990430c")
        #expect(reference.recipePackManifestSHA256.count == 64)
    }

    @Test("bundled Windows unattended qualification reference is exact and payload-free")
    func bundledWindowsReference() throws {
        let reference = try #require(
            try RecipePackManifest.builtInAutomatedInstallReference(
                for: .windows,
                recipeID: "org.pxestudio.windows11.ltsc2024"
            )
        )
        let expectedVersion = RecipePackManifest.builtInCore.version

        #expect(reference.adapter == .windowsUnattend)
        #expect(reference.recipePack.packID == "org.pxestudio.core")
        #expect(reference.recipePack.version == expectedVersion)
        #expect(reference.bundleAsset.relativePath.rawValue == "automation/windows/unattend-qualification.xml")
        #expect(reference.bundleAsset.byteCount > 0)
        #expect(reference.bundleAsset.sha256.count == 64)
        #expect(reference.recipePackManifestSHA256.count == 64)
    }

    @Test("every verified Windows family uses the same profile-bound unattended adapter")
    func bundledWindowsReferenceDoesNotRequireOneRecipeID() throws {
        let reference = try #require(
            try RecipePackManifest.builtInAutomatedInstallReference(
                for: .windows,
                recipeID: "vendor.imported.windows.iso"
            )
        )

        #expect(reference.adapter == .windowsUnattend)
        #expect(reference.bundleAsset.relativePath.rawValue == "automation/windows/unattend-qualification.xml")
    }

    @Test("Windows Setup names preserve inspected order, punctuation and UTF-8 through a snapshot")
    func windowsSetupEditionNames() throws {
        let names = ["Windows, Education", "教育版", "Pro", "PRO", " Pro ", "E\u{301}dition"]
        var metadata = ["windows.language": "en-US"]
        WindowsSetupEditions.record(names, in: &metadata)
        #expect(metadata["windows.language"] == "en-US")
        #expect(metadata["windows.editions"] == names.joined(separator: ", "))
        let data = try JSONEncoder().encode(metadata)
        let decoded = try JSONDecoder().decode([String: String].self, from: data)
        let recovered = try #require(WindowsSetupEditions.names(in: decoded))
        #expect(recovered.map { Array($0.utf8) } == names.map { Array($0.utf8) })

        WindowsSetupEditions.record(["A, B"], in: &metadata)
        #expect(WindowsSetupEditions.names(in: metadata) == ["A, B"])
        WindowsSetupEditions.record(["A", "B"], in: &metadata)
        #expect(metadata["windows.editions"] == "A, B")
        #expect(WindowsSetupEditions.names(in: metadata) == ["A", "B"])
    }

    @Test("Windows edition boundaries fit the inspection limits without another list of names")
    func windowsSetupEditionBounds() throws {
        let names = (100...163).map { String(repeating: "界", count: 84) + String($0) }
        var metadata: [String: String] = [:]
        WindowsSetupEditions.record(names, in: &metadata)
        #expect(WindowsSetupEditions.names(in: metadata) == names)
        let encoded = try #require(metadata["windows.editionUTF8Lengths"])
        #expect(encoded.utf8.count == 88)
        let bytes = try JSONEncoder().encode(metadata).count
        metadata["windows.editionUTF8Lengths"] = nil
        let legacyBytes = try JSONEncoder().encode(metadata).count
        #expect(bytes - legacyBytes <= 120)
        #expect(WindowsSetupEditions.names(in: metadata) == nil)

        for invalid in [[], names + ["Extra"], [names[0] + "X"], [""], ["A\nB"], ["A", "A"], ["É", "E\u{301}"]] {
            WindowsSetupEditions.record(["Old"], in: &metadata)
            WindowsSetupEditions.record(invalid, in: &metadata)
            #expect(metadata["windows.editionUTF8Lengths"] == nil)
            #expect(WindowsSetupEditions.names(in: metadata) == nil)
        }
    }

    @Test("Legacy display text and malformed edition boundaries never yield guessed choices")
    func windowsSetupEditionCorruption() {
        func decode(_ text: String, _ lengths: [UInt8]) -> [String]? {
            WindowsSetupEditions.names(in: [
                "windows.editions": text,
                "windows.editionUTF8Lengths": Data(lengths).base64EncodedString()
            ])
        }
        #expect(WindowsSetupEditions.names(in: ["windows.editions": "Pro"]) == nil)
        for encoded in ["", "!", "AR==", String(repeating: "A", count: 89)] {
            #expect(WindowsSetupEditions.names(in: [
                "windows.editions": "A", "windows.editionUTF8Lengths": encoded
            ]) == nil)
        }
        #expect(decode("A, B", [0, 2]) == nil)
        #expect(decode("A: B", [1, 1]) == nil)
        #expect(decode("A, B", [1]) == nil)
        #expect(decode("A, B", [1, 2]) == nil)
        #expect(decode("A, A", [1, 1]) == nil)
        #expect(decode("界", [1]) == nil)
        #expect(decode("A\nB", [3]) == nil)
        #expect(decode(String(repeating: "A", count: 16_447), [1]) == nil)
        let excess = (100...164).map(String.init).joined(separator: ", ")
        #expect(decode(excess, Array(repeating: 3, count: 65)) == nil)
    }

    @Test("manual is the durable default and automation metadata is paired")
    func modeAndReferencePairing() throws {
        let imageID = UUID()
        let manual = BootProfile(name: "Interactive", imageID: imageID)
        try manual.validateForPersistence()
        #expect(manual.installMode == .manual)
        #expect(manual.automatedInstall == nil)

        var missingBundle = manual
        missingBundle.installMode = .automated
        #expect(throws: CatalogMetadataContractError.self) {
            try missingBundle.validateForPersistence()
        }

        var manualWithBundle = manual
        manualWithBundle.automatedInstall = try configurationReference()
        #expect(throws: CatalogMetadataContractError.self) {
            try manualWithBundle.validateForPersistence()
        }

        var automated = manual
        automated.installMode = .automated
        automated.automatedInstall = try configurationReference()
        try automated.validateForPersistence()

        #expect(BootInstallPublicationPolicy.blockReason(for: manual) == nil)
        #expect(
            BootInstallPublicationPolicy.blockReason(for: missingBundle) == .configurationMissing
        )
        #expect(BootInstallPublicationPolicy.blockReason(for: automated) == nil)
    }

    @Test("configuration references contain identity and digests but no configuration payload")
    func configurationReferenceIsMetadataOnly() throws {
        let profile = BootProfile(
            name: "Prepared autoinstall",
            imageID: UUID(),
            isEnabled: false,
            isDefault: false,
            installMode: .automated,
            automatedInstall: try configurationReference()
        )
        try profile.validateForPersistence()

        let encoded = try JSONEncoder().encode(profile)
        let object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let automation = try #require(object["automatedInstall"] as? [String: Any])
        #expect(Set(automation.keys) == [
            "adapter", "recipePack", "recipePackManifestSHA256", "bundleAsset",
        ])
        let bundle = try #require(automation["bundleAsset"] as? [String: Any])
        #expect(Set(bundle.keys) == ["relativePath", "byteCount", "sha256"])
        #expect(String(decoding: encoded, as: UTF8.self).localizedCaseInsensitiveContains("password") == false)
    }

    @Test("Action Required customization is typed, provenance-bearing, and never publication evidence")
    func customizationDraftRoundTripsAndValidates() throws {
        let asset = BootAsset(
            kind: .windowsBootWIM,
            relativePath: try ManagedRelativePath("sources/boot.wim"),
            byteCount: 4_096,
            sha256: String(repeating: "a", count: 64)
        )
        let fact = BootMetadataFact(
            key: "windows.build",
            value: "26100",
            origin: .observed,
            source: "mounted-media-parser",
            parserVersion: "parser-1"
        )
        let customization = BootInstallCustomizationProfile(
            displayName: "Windows lab draft",
            notes: "Review before use.",
            family: .windows,
            baseFamily: .windows,
            release: "11",
            edition: "Pro",
            language: "en-GB",
            architecture: .x86_64,
            partitionLayout: "gpt",
            firmwareIntent: [.uefiX64],
            secureBootIntent: .notRequired,
            sourceMode: .referencedInPlace,
            assets: [asset],
            firmwareBranches: [BootFirmwareBranch(firmware: .uefiX64, kernelArguments: ["quiet"], assetPaths: [asset.relativePath])],
            recipeDraft: BootRecipeDraft(identifier: "draft.windows", notes: "Not qualified."),
            observedFacts: [fact],
            suggestions: [BootMetadataFact(key: "windows.edition", value: "Pro", origin: .suggested, source: "provider-hint", parserVersion: "provider-1")],
            overrides: [BootMetadataFact(key: "windows.language", value: "en-GB", origin: .userOverride, source: "owner", parserVersion: "manual-1")],
            blockedReasons: ["Q2 is not qualified."],
            warnings: ["User override does not unlock publication."]
        )
        let profile = BootProfile(
            name: "Windows lab draft",
            imageID: UUID(),
            isEnabled: false,
            isDefault: false,
            allowedFirmware: [.uefiX64],
            customization: customization
        )
        try profile.validateForPersistence()
        let encoded = try JSONEncoder().encode(profile)
        let decoded = try JSONDecoder().decode(BootProfile.self, from: encoded)
        #expect(decoded.customization == customization)
        #expect(BootClientPublicationPolicy.blockReason(for: .windows) == .windowsQ2EvidenceRequired)
        #expect(String(decoding: encoded, as: UTF8.self).localizedCaseInsensitiveContains("password") == false)
    }

    @Test("customization validation diagnostics identify the actual fact field")
    func customizationValidationNamesFactField() throws {
        let duplicate = BootMetadataFact(
            key: "windows.build",
            value: "26100",
            origin: .observed,
            source: "fixture",
            parserVersion: "fixture-1"
        )
        let customization = BootInstallCustomizationProfile(
            observedFacts: [duplicate, duplicate]
        )
        let profile = BootProfile(name: "Invalid draft", imageID: UUID(), customization: customization)
        do {
            try profile.validateForPersistence()
            Issue.record("Expected duplicate customization facts to be rejected.")
        } catch let error as CatalogMetadataContractError {
            #expect(error.localizedDescription.contains("observed customization fact"))
            #expect(!error.localizedDescription.contains("(field)"))
        }
    }

    @Test("adapter metadata is OS-specific and publication availability is honest")
    func capabilityMetadata() {
        let ubuntuOptions = BootInstallCapabilityCatalog.options(for: .ubuntu)
        let manual = ubuntuOptions.first { $0.mode == .manual }
        let automated = ubuntuOptions.first { $0.mode == .automated }
        #expect(manual?.isAvailable == true)
        #expect(automated?.isAvailable == true)
        #expect(automated?.adapters == [.ubuntuAutoinstall])
        #expect(automated?.help.contains("exact signed, hash-bound NoCloud bundle") == true)

        #expect(AutomatedInstallAdapter.windowsUnattend.supports(.windows))
        #expect(!AutomatedInstallAdapter.windowsUnattend.supports(.ubuntu))
        #expect(BootInstallCapabilityCatalog.options(for: .unknown)
            .first(where: { $0.mode == .automated })?.adapters.isEmpty == true)

        let windowsOptions = BootInstallCapabilityCatalog.options(for: .windows)
        #expect(windowsOptions.first(where: { $0.mode == .manual })?.title == "Manual")
        #expect(windowsOptions.first(where: { $0.mode == .automated })?.title == "Unattended")
        #expect(windowsOptions.first(where: { $0.mode == .automated })?.isAvailable == true)
        let windowsReference = try? RecipePackManifest.builtInAutomatedInstallReference(
            for: .windows,
            recipeID: "org.pxestudio.windows11.ltsc2024"
        )
        #expect(windowsReference != nil)
    }

    @Test("verified Windows unattended configuration is enableable before Q2 publication")
    func windowsConfigurationAndPublicationGatesAreSeparate() throws {
        let reference = try #require(
            try RecipePackManifest.builtInAutomatedInstallReference(
                for: .windows,
                recipeID: "org.pxestudio.windows11.ltsc2024"
            )
        )
        let profile = BootProfile(
            name: "Windows unattended profile",
            imageID: UUID(),
            isEnabled: true,
            isDefault: false,
            allowedFirmware: [.uefiX64],
            installMode: .automated,
            windowsSMBMode: .notRequired,
            automatedInstall: reference,
            unattendedPayload: .windowsUnattend(WindowsUnattendConfiguration())
        )

        try profile.validateForPersistence()
        #expect(BootInstallPublicationPolicy.configurationBlockReason(for: profile) == nil)
        #expect(BootInstallPublicationPolicy.blockReason(for: profile) == .adapterNotQualified)
        #expect(AutomatedInstallAdapter.windowsUnattend.isConfigurationAvailable)
        #expect(!AutomatedInstallAdapter.windowsUnattend.isPublicationAvailable)
    }

    @Test("SMB source access is optional for explicit local Windows profiles")
    func optionalSMBProfileModesAreExplicit() throws {
        let windowsReference = try #require(
            try RecipePackManifest.builtInAutomatedInstallReference(
                for: .windows,
                recipeID: "org.pxestudio.windows11.ltsc2024"
            )
        )
        var localSource = BootProfile(
            name: "Windows local source",
            imageID: UUID(),
            windowsSMBMode: .notRequired
        )
        try localSource.validateForPersistence()
        localSource.installMode = .automated
        localSource.automatedInstall = windowsReference
        localSource.isEnabled = true
        try localSource.validateForPersistence()

        var enabled = BootProfile(
            name: "Windows guest lab",
            imageID: UUID(),
            windowsSMBMode: .guestLabNonQualifying
        )
        #expect(throws: CatalogMetadataContractError.self) {
            try enabled.validateForPersistence()
        }

        enabled.isEnabled = false
        try enabled.validateForPersistence()
        #expect(enabled.windowsSMBMode.displayName.contains("not Q2"))
        #expect(localSource.windowsSMBMode.displayName.contains("not required"))
    }

    @Test("client publication distinguishes local readiness from retained boot qualification")
    func clientPublicationQualification() {
        #expect(BootClientPublicationPolicy.blockReason(for: .ubuntu) == .ubuntuQ0Q1EvidenceRequired)
        #expect(BootClientPublicationPolicy.blockReason(for: .windows) == .windowsQ2EvidenceRequired)
        for family in [OperatingSystemFamily.debian, .fedora, .archLinux, .custom, .unknown] {
            #expect(
                BootClientPublicationPolicy.blockReason(for: family)
                    == .familyQualificationEvidenceRequired
            )
        }
        #expect(
            BootClientPublicationPolicy.blockReason(for: .ubuntu)?.serviceMessage.contains("Q0/Q1") == true
        )
        #expect(
            BootClientPublicationPolicy.blockReason(for: .windows)?.serviceMessage.contains("Q2") == true
        )
        #expect(
            BootClientPublicationPolicy.blockReason(for: .archLinux)?.serviceMessage.contains("qualification") == true
        )
    }

    @Test("client publication requires every exact gate and dimension")
    func clientPublicationRequiresExactAcceptedEvidence() throws {
        let now = Date(timeIntervalSince1970: 2_000)
        let dimensions = qualificationDimensions(
            imageSHA256: String(repeating: "a", count: 64),
            generationID: UUID(),
            firmware: .uefiX64,
            secureBoot: false
        )
        let q0 = try passedQualificationRecord(gate: .q0, dimensions: dimensions)
        let q1 = try passedQualificationRecord(gate: .q1, dimensions: dimensions)

        #expect(
            BootClientPublicationPolicy.blockReason(
                for: .ubuntu,
                qualificationRecords: [q0],
                dimensions: [dimensions],
                now: now
            ) == .ubuntuQ0Q1EvidenceRequired
        )
        #expect(
            BootClientPublicationPolicy.blockReason(
                for: .ubuntu,
                qualificationRecords: [q0, q1],
                dimensions: [dimensions],
                now: now
            ) == nil
        )

        var changedImage = dimensions
        changedImage.imageSHA256 = String(repeating: "b", count: 64)
        #expect(
            BootClientPublicationPolicy.blockReason(
                for: .ubuntu,
                qualificationRecords: [q0, q1],
                dimensions: [changedImage],
                now: now
            ) == .ubuntuQ0Q1EvidenceRequired
        )

        var changedFirmware = dimensions
        changedFirmware.firmware = .legacyBIOS
        #expect(
            BootClientPublicationPolicy.blockReason(
                for: .ubuntu,
                qualificationRecords: [q0, q1],
                dimensions: [changedFirmware],
                now: now
            ) == .ubuntuQ0Q1EvidenceRequired
        )
    }

    private func qualificationDimensions(
        imageSHA256: String,
        generationID: UUID,
        firmware: FirmwareMode,
        secureBoot: Bool
    ) -> QualificationEvidenceDimensions {
        QualificationEvidenceDimensions(
            imageSHA256: imageSHA256,
            imageByteCount: 4_096,
            recipeID: "org.pxestudio.ubuntu.lts",
            recipeManifestSHA256: String(repeating: "c", count: 64),
            appBuild: "0.1.0+1",
            helperBuild: "0.1.0+1",
            toolchainSHA256: String(repeating: "d", count: 64),
            generationID: generationID,
            firmware: firmware,
            secureBoot: secureBoot,
            machineIdentifier: "test-machine",
            topologySHA256: String(repeating: "e", count: 64),
            clientArchitecture: .x86_64,
            installMode: .manual
        )
    }

    private func passedQualificationRecord(
        gate: QualificationGate,
        dimensions: QualificationEvidenceDimensions
    ) throws -> QualificationEvidenceRecord {
        let artifact = QualificationEvidenceArtifact(
            relativePath: "evidence/manifest.json",
            sha256: String(repeating: "f", count: 64),
            byteCount: 64,
            classification: .manifest
        )
        let manifest = BootEvidenceManifest(
            captureFilter: "udp port 67 or udp port 4011",
            terminalOutcome: "test terminal outcome",
            artifacts: [artifact],
            capturedAt: Date(timeIntervalSince1970: 1_000)
        )
        return QualificationEvidenceRecord(
            schemaVersion: 1,
            gate: gate,
            status: .passed,
            dimensions: dimensions,
            bootEvidence: manifest,
            retainedArtifacts: [artifact],
            authorityID: "test-authority",
            capturedAt: Date(timeIntervalSince1970: 1_000),
            expiresAt: Date(timeIntervalSince1970: 3_000)
        )
    }

    private func configurationReference() throws -> AutomatedInstallConfigurationReference {
        AutomatedInstallConfigurationReference(
            adapter: .ubuntuAutoinstall,
            recipePack: RecipePackVersionReference(
                packID: "org.example.ubuntu-automation",
                version: try #require(SemanticVersion("1.0.0"))
            ),
            recipePackManifestSHA256: String(repeating: "a", count: 64),
            bundleAsset: RecipePackSupportAsset(
                relativePath: try ManagedRelativePath("automation/ubuntu/config.pxebundle"),
                byteCount: 4_096,
                sha256: String(repeating: "b", count: 64)
            )
        )
    }
}
