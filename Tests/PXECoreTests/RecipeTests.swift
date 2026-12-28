import Foundation
import Testing
@testable import PXECore

@Suite("Recipe manifests and matching")
struct RecipeTests {
    @Test("Bundled recipes validate and round-trip as a manifest")
    func builtInsRoundTrip() throws {
        try RecipeManifestParser.validate(.builtIn)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(BootRecipeManifest.builtIn)
        let decoded = try RecipeManifestParser.decode(data)

        #expect(decoded == .builtIn)
        #expect(decoded.recipes.map(\.family).contains(.ubuntu))
        #expect(decoded.recipes.map(\.family).contains(.windows))
        #expect(decoded.recipes.map(\.strategy).contains(.windowsWIM))
        #expect(decoded.recipes.first(where: { $0.family == .windows })?.installationSourceStrategy == .sessionReadOnlySMB)
        #expect(decoded.recipes.allSatisfy { $0.secureBootPolicy == .unsupported })
    }

    @Test("Ubuntu media resolves required boot assets")
    func matchesUbuntu() throws {
        let inspection = try ISOInspection(
            volumeLabel: "Ubuntu 26.04 LTS amd64",
            architecture: .x86_64,
            release: "26.04",
            rawRelativePaths: [
                ".disk/info",
                "casper/vmlinuz",
                "casper/initrd",
                "boot/grub/efi.img",
            ]
        )

        let match = RecipeMatcher.bestMatch(in: .builtIn, inspection: inspection)
        #expect(match?.recipe.id == "org.pxestudio.ubuntu.lts")
        #expect(match?.resolvedAssets["kernel"]?.rawValue == "casper/vmlinuz")
        #expect(match?.resolvedAssets["initrd"]?.rawValue == "casper/initrd")
    }

    @Test("Unqualified Windows media has no bundled boot recipe")
    func rejectsUnqualifiedWindowsMedia() throws {
        let paths = ["sources/boot.wim", "boot/bcd", "boot/boot.sdi", "bootmgr"]
        let windows10 = try ISOInspection(
            architecture: .x86_64,
            rawRelativePaths: paths,
            metadata: ["ProductName": "Windows 10 Enterprise"]
        )
        let windows11 = try ISOInspection(
            architecture: .x86_64,
            rawRelativePaths: paths,
            metadata: ["productName": "Windows 11 Pro"]
        )

        #expect(RecipeMatcher.bestMatch(in: .builtIn, inspection: windows10) == nil)
        #expect(RecipeMatcher.bestMatch(in: .builtIn, inspection: windows11) == nil)
    }

    @Test("Inspected Windows metadata selects the generic layout across client builds",
          arguments: ["19045.0", "26100.1742", "26300.9457"])
    func matchesInspectedWindows(release: String) throws {
        let inspection = try ISOInspection(
            volumeLabel: "Windows renamed installation media",
            architecture: .x86_64,
            release: release,
            rawRelativePaths: ["boot/bcd", "boot/boot.sdi", "sources/boot.wim"],
            metadata: [BootRecipeManifest.inspectedWindowsMetadataKey: BootRecipeManifest.inspectedWindowsMetadataValue]
        )
        let match = try #require(RecipeMatcher.bestMatch(in: .builtIn, inspection: inspection))
        #expect(match.recipe.id == BootRecipeManifest.inspectedWindowsRecipeID)
        #expect(match.recipe.readinessTier == .experimental)
        #expect(match.recipe.validatedReleasePatterns.isEmpty)
        #expect(match.recipe.installationSourceStrategy == .sessionReadOnlySMB)
        #expect(Set(match.resolvedAssets.values.map(\.rawValue)) == Set(inspection.relativePaths.map(\.rawValue)))
    }

    @Test("The generic Windows layout requires the exact inspection marker", arguments: [nil, "filename-only", "arm64-client-v1"] as [String?])
    func genericWindowsRejectsMissingInspectionMarker(marker: String?) throws {
        let recipe = try #require(BootRecipeManifest.builtIn.recipes.first { $0.id == BootRecipeManifest.inspectedWindowsRecipeID })
        let inspection = try ISOInspection(
            volumeLabel: "Windows 11",
            architecture: .x86_64,
            release: "26300.9457",
            rawRelativePaths: ["boot/bcd", "boot/boot.sdi", "sources/boot.wim"],
            metadata: marker.map { [BootRecipeManifest.inspectedWindowsMetadataKey: $0] } ?? [:]
        )
        #expect(RecipeMatcher.match(recipe: recipe, inspection: inspection) == nil)
    }

    @Test("Foreign architectures cannot borrow a generic x64 Windows layout",
          arguments: [MachineArchitecture.arm64, .i386])
    func genericWindowsRejectsForeignArchitecture(architecture: MachineArchitecture) throws {
        let recipe = try #require(BootRecipeManifest.builtIn.recipes.first { $0.id == BootRecipeManifest.inspectedWindowsRecipeID })
        let inspection = try ISOInspection(
            architecture: architecture,
            release: "26300.9457",
            rawRelativePaths: ["boot/bcd", "boot/boot.sdi", "sources/boot.wim"],
            metadata: [BootRecipeManifest.inspectedWindowsMetadataKey: BootRecipeManifest.inspectedWindowsMetadataValue]
        )
        #expect(RecipeMatcher.match(recipe: recipe, inspection: inspection) == nil)
    }

    @Test("Inspection metadata does not replace a required Windows boot asset",
          arguments: ["boot/bcd", "boot/boot.sdi", "sources/boot.wim"])
    func genericWindowsRejectsIncompleteLayout(missingPath: String) throws {
        let recipe = try #require(BootRecipeManifest.builtIn.recipes.first { $0.id == BootRecipeManifest.inspectedWindowsRecipeID })
        let inspection = try ISOInspection(
            architecture: .x86_64,
            release: "26300.9457",
            rawRelativePaths: ["boot/bcd", "boot/boot.sdi", "sources/boot.wim"].filter { $0 != missingPath },
            metadata: [BootRecipeManifest.inspectedWindowsMetadataKey: BootRecipeManifest.inspectedWindowsMetadataValue]
        )
        #expect(RecipeMatcher.match(recipe: recipe, inspection: inspection) == nil)
    }

    @Test("The retained historical LTSC fixture keeps its exact recipe without a new inspection marker")
    func historicalWindowsFixtureKeepsRecipe() throws {
        let fixture = try #require(RecipePackManifest.builtInCore.fixtures.first {
            $0.id == "windows11-ltsc2024-26100.1742-amd64"
        })
        let match = try #require(RecipeMatcher.bestMatch(in: .builtIn, inspection: fixture.inspection))
        #expect(match.recipe.id == "org.pxestudio.windows11.ltsc2024")
        #expect(match.recipe.readinessTier == .ready)
        #expect(match.recipe.validatedReleasePatterns == ["26100.1742"])
    }

    @Test("Debian netinst and live layouts are both supported")
    func matchesDebianVariants() throws {
        let fixtures = [
            ["install.amd/vmlinuz", "install.amd/initrd.gz", "isolinux/menu.cfg"],
            ["live/vmlinuz-6.12-amd64", "live/initrd.img-6.12-amd64", "boot/grub/grub.cfg"],
        ]
        for paths in fixtures {
            let inspection = try ISOInspection(
                volumeLabel: "Debian 13.0.0 amd64",
                architecture: .x86_64,
                rawRelativePaths: paths
            )
            let match = RecipeMatcher.bestMatch(in: .builtIn, inspection: inspection)
            #expect(match?.recipe.id == "org.pxestudio.debian.stable")
            #expect(match?.resolvedAssets["kernel"] != nil)
            #expect(match?.resolvedAssets["initrd"] != nil)
        }
    }

    @Test("Fedora Workstation and Server share the validated PXE layout")
    func matchesFedoraVariants() throws {
        for label in ["Fedora-WS-Live-44-1-2", "Fedora-Server-dvd-x86_64-44"] {
            let inspection = try ISOInspection(
                volumeLabel: label,
                architecture: .x86_64,
                rawRelativePaths: ["images/pxeboot/vmlinuz", "images/pxeboot/initrd.img"]
            )
            #expect(RecipeMatcher.bestMatch(in: .builtIn, inspection: inspection)?.recipe.id == "org.pxestudio.fedora")
        }
    }

    @Test("Arch monthly media matches its x86-64 kernel and initramfs")
    func matchesArchMonthly() throws {
        let inspection = try ISOInspection(
            volumeLabel: "ARCH_202607",
            architecture: .x86_64,
            release: "2026.08.01",
            rawRelativePaths: [
                "arch/boot/x86_64/vmlinuz-linux",
                "arch/boot/x86_64/initramfs-linux.img",
            ]
        )
        #expect(RecipeMatcher.bestMatch(in: .builtIn, inspection: inspection)?.recipe.id == "org.pxestudio.archlinux")
    }

    @Test("A recipe cannot advertise missing required assets")
    func rejectsIncompleteMedia() throws {
        let inspection = try ISOInspection(
            volumeLabel: "Fedora-Workstation-44",
            architecture: .x86_64,
            rawRelativePaths: ["images/pxeboot/vmlinuz"]
        )
        #expect(RecipeMatcher.bestMatch(in: .builtIn, inspection: inspection) == nil)
    }

    @Test("Recipe path policy controls required files, optional evidence and wildcard assets")
    func pathCaseRules() throws {
        var recipe = try #require(BootRecipeManifest.builtIn.recipes.first { $0.family == .ubuntu })
        recipe.pathCasePolicy = .exact
        recipe.detection.requiredPathPatterns = ["casper/vmlinuz"]
        recipe.detection.optionalPathPatterns = ["Extras/*.cfg"]
        recipe.assets = [.init(role: "initrd", kind: .initrd, candidatePaths: ["casper/initrd*"])]
        var inspection = try ISOInspection(
            volumeLabel: "UBUNTU", architecture: .x86_64,
            rawRelativePaths: ["casper/vmlinuz", "casper/INITRD.img", "extras/boot.cfg"]
        )
        #expect(RecipeMatcher.match(recipe: recipe, inspection: inspection) == nil)
        inspection.relativePaths.append(try ManagedRelativePath("casper/initrd.img"))
        let exact = try #require(RecipeMatcher.match(recipe: recipe, inspection: inspection))
        #expect(exact.resolvedAssets["initrd"]?.rawValue == "casper/initrd.img")
        recipe.pathCasePolicy = .insensitive
        let folded = try #require(RecipeMatcher.match(recipe: recipe, inspection: inspection))
        #expect(folded.resolvedAssets["initrd"]?.rawValue == "casper/INITRD.img")
        #expect(folded.score == exact.score + 2)
    }

    @Test("Manifest validation rejects duplicate IDs and unsafe path rules")
    func validatesManifest() throws {
        let recipe = try #require(BootRecipeManifest.builtIn.recipes.first)
        do {
            try RecipeManifestParser.validate(BootRecipeManifest(recipes: [recipe, recipe]))
            Issue.record("Duplicate recipes should fail validation")
        } catch let error as RecipeManifestError {
            #expect(error == .duplicateRecipeID(recipe.id))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        var unsafe = recipe
        unsafe.assets[0].candidatePaths = ["../../etc/passwd"]
        do {
            try RecipeManifestParser.validate(BootRecipeManifest(recipes: [unsafe]))
            Issue.record("Unsafe recipe paths should fail validation")
        } catch let error as RecipeManifestError {
            #expect(error == .invalidPathPattern(recipeID: unsafe.id, pattern: "../../etc/passwd"))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
}
