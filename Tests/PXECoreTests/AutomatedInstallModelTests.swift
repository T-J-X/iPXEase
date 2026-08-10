import Foundation
import Testing
@testable import PXECore

@Suite("Automated-install profile foundation")
struct AutomatedInstallModelTests {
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
        #expect(
            BootInstallPublicationPolicy.blockReason(for: automated) == .adapterNotQualified
        )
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

    @Test("adapter metadata is OS-specific and publication availability is honest")
    func capabilityMetadata() {
        let ubuntuOptions = BootInstallCapabilityCatalog.options(for: .ubuntu)
        let manual = ubuntuOptions.first { $0.mode == .manual }
        let automated = ubuntuOptions.first { $0.mode == .automated }
        #expect(manual?.isAvailable == true)
        #expect(automated?.isAvailable == false)
        #expect(automated?.adapters == [.ubuntuAutoinstall])
        #expect(automated?.help.contains("not yet available") == true)

        #expect(AutomatedInstallAdapter.windowsUnattend.supports(.windows))
        #expect(!AutomatedInstallAdapter.windowsUnattend.supports(.ubuntu))
        #expect(BootInstallCapabilityCatalog.options(for: .unknown)
            .first(where: { $0.mode == .automated })?.adapters.isEmpty == true)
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
