import CryptoKit
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Mounted Windows installation media inspection")
struct WindowsMediaInspectorTests {
    @Test("An unlisted ISO identity receives actual WIM facts and a bound SetupHost digest")
    func unlistedWindowsMediaHasDeterministicFacts() throws {
        try withMedia { fixture in
            let originalInstall = try Data(contentsOf: fixture.file("sources/install.wim"))
            let originalBoot = try Data(contentsOf: fixture.file("sources/boot.wim"))
            let result = try fixture.inspect()
            #expect(WindowsMediaQualificationCatalog.match(sha256: fixture.isoSHA256,
                                                          byteCount: fixture.isoByteCount) == nil)
            #expect(result.descriptor.isoSHA256 == fixture.isoSHA256)
            #expect(result.descriptor.isoByteCount == fixture.isoByteCount)
            #expect(result.descriptor.metadata.qualificationID == "inspected-windows-wim-v1-\(fixture.isoSHA256)")
            #expect(result.descriptor.metadata.build == 26_300)
            #expect(result.descriptor.metadata.servicingBuild == 9_457)
            #expect(result.descriptor.metadata.bootBuild == 26_100)
            #expect(result.descriptor.metadata.bootServicingBuild == 9_457)
            #expect(result.descriptor.metadata.language == "en-US")
            #expect(result.descriptor.metadata.bootIndex == 2)
            #expect(result.descriptor.metadata.editions == ["Windows 11 Enterprise", "Windows 11 IoT Enterprise"])
            #expect(result.bootWIM.bootImage?.build == 26_100)
            #expect(result.installWIM.entries.allSatisfy { $0.build == 26_300 })
            #expect(result.supportedFirmware == [.bios, .uefiX64])
            #expect(!result.supportedFirmware.contains(.secureBootX64))
            let host = try #require(result.descriptor.requiredFiles.first { $0.relativePath == "sources/setuphost.exe" })
            #expect(host.sha256 == digest(try Data(contentsOf: fixture.file("sources/setuphost.exe"))))
            #expect(host.byteCount == 1_024)
            #expect(result.descriptor.requiredFiles.count == 7)
            #expect(try Data(contentsOf: fixture.file("sources/install.wim")) == originalInstall)
            #expect(try Data(contentsOf: fixture.file("sources/boot.wim")) == originalBoot)
        }
    }

    @Test("Driver capability comes from executing WinPE, independently of the installation WIM",
          arguments: [(UInt32(19_041), UInt32(26_300), false),
                      (26_100, 26_300, true), (26_100, 22_631, true)])
    func independentBootVersion(bootBuild: UInt32, installBuild: UInt32, supported: Bool) throws {
        try withMedia { fixture in
            try fixture.writeBootWIM(build: bootBuild, servicingBuild: 123)
            try fixture.writeInstallWIM(entries: [fixture.image(1, build: installBuild, servicingBuild: 456)])
            let inspection = try fixture.inspect()
            #expect(inspection.descriptor.metadata.build == Int(installBuild))
            #expect(inspection.descriptor.metadata.servicingBuild == 456)
            #expect(inspection.descriptor.metadata.bootBuild == Int(bootBuild))
            #expect(inspection.descriptor.metadata.bootServicingBuild == 123)
            #expect(inspection.descriptor.metadata.supportsSetupDriverDelivery == supported)
        }
    }

    @Test("The header selects the boot index; index two is not hardcoded", arguments: [1, 2])
    func actualBootIndex(index: Int) throws {
        try withMedia { fixture in
            try fixture.writeBootWIM(bootIndex: index)
            let result = try fixture.inspect()
            #expect(result.descriptor.metadata.bootIndex == index)
            #expect(result.bootWIM.bootImage?.index == index)
        }
    }

    @Test("Missing or non-WinPE selected boot images do not become ready", arguments: [0, 1, 2])
    func invalidSelectedBootImage(kind: Int) throws {
        try withMedia { fixture in
            switch kind {
            case 0: try fixture.writeBootWIM(bootIndex: 0)
            case 1: try fixture.writeBootWIM(installationType: "Client")
            default: try fixture.writeBootWIM(major: 6)
            }
            #expect(throws: WindowsMediaInspectionError.invalidBootImage) { try fixture.inspect() }
        }
    }

    @Test("Architecture is established by WIM metadata, not amd64 names",
          arguments: [(UInt16(12), true), (0, true), (12, false), (0, false)])
    func wrongWIMArchitecture(code: UInt16, boot: Bool) throws {
        try withMedia { fixture in
            if boot {
                try fixture.writeBootWIM(architecture: code)
            } else {
                try fixture.writeInstallWIM(entries: [fixture.image(1, architecture: code)])
            }
            #expect(throws: WindowsMediaInspectionError.unsupportedArchitecture) { try fixture.inspect() }
        }
    }

    @Test("ESD and split SWM layouts require their own preparation route", arguments: ["install.esd", "install.swm"])
    func unsupportedInstallationContainer(name: String) throws {
        try withMedia { fixture in
            try FileManager.default.moveItem(at: fixture.file("sources/install.wim"),
                                            to: fixture.file("sources/\(name)"))
            #expect(throws: WindowsMediaInspectionError.unsupportedInstallationLayout) { try fixture.inspect() }
        }
    }

    @Test("Missing install.wim remains an actionable missing-source failure")
    func noInstallationImage() throws {
        try withMedia { fixture in
            try FileManager.default.removeItem(at: fixture.file("sources/install.wim"))
            #expect(throws: WindowsMediaInspectionError.missingRequiredFile("sources/install.wim")) {
                try fixture.inspect()
            }
        }
    }

    @Test("Incomplete edition, language and version metadata never acquire defaults", arguments: [0, 1, 2, 3])
    func missingInstallMetadata(kind: Int) throws {
        try withMedia { fixture in
            let entry: String
            switch kind {
            case 0: entry = fixture.image(1, edition: "")
            case 1: entry = fixture.image(1).replacingOccurrences(
                of: "<LANGUAGES><LANGUAGE>en-US</LANGUAGE><DEFAULT>en-US</DEFAULT></LANGUAGES>", with: ""
            )
            case 2: entry = fixture.image(1, name: "")
            default: entry = fixture.image(1).replacingOccurrences(of: "<SPBUILD>9457</SPBUILD>", with: "")
            }
            try fixture.writeInstallWIM(entries: [entry])
            #expect(throws: WindowsMediaInspectionError.incompleteInstallMetadata) { try fixture.inspect() }
        }
    }

    @Test("Mixed installation builds, servicing revisions and default languages are refused", arguments: [0, 1, 2])
    func conflictingInstallFacts(kind: Int) throws {
        try withMedia { fixture in
            let second = fixture.image(2, name: "Windows 11 IoT Enterprise", edition: "IoTEnterprise",
                                       build: kind == 0 ? 26_100 : 26_300,
                                       servicingBuild: kind == 1 ? 1 : 9_457,
                                       language: kind == 2 ? "de-DE" : "en-US")
            try fixture.writeInstallWIM(entries: [fixture.image(1), second])
            #expect(throws: WindowsMediaInspectionError.conflictingInstallMetadata) { try fixture.inspect() }
        }
    }

    @Test("Edition metadata is preserved while the title respects the catalog UTF-8 bound")
    func boundedUnicodeTitle() throws {
        try withMedia { fixture in
            let longName = String(repeating: "界", count: 85)
            try fixture.writeInstallWIM(entries: [fixture.image(1, name: longName),
                                                   fixture.image(2, name: "Windows 11 IoT Enterprise", edition: "IoTEnterprise")])
            let result = try fixture.inspect()
            #expect(result.descriptor.metadata.editions.first == longName)
            #expect(result.descriptor.displayName.utf8.count <= 255)
            #expect(result.descriptor.displayName.hasSuffix("(2 editions)"))
        }
    }

    @Test("Malformed language tags cannot become installation locale facts", arguments: ["-", "en--US", "en_US"])
    func malformedLanguage(language: String) throws {
        try withMedia { fixture in
            try fixture.writeInstallWIM(entries: [fixture.image(1, language: language)])
            #expect(throws: WindowsMediaInspectionError.incompleteInstallMetadata) { try fixture.inspect() }
        }
    }

    @Test("A multilingual installation WIM must declare its default locale")
    func multilingualDefaultCannotBeGuessed() throws {
        try withMedia { fixture in
            let entry = fixture.image(1).replacingOccurrences(
                of: "<LANGUAGE>en-US</LANGUAGE><DEFAULT>en-US</DEFAULT>",
                with: "<LANGUAGE>en-US</LANGUAGE><LANGUAGE>de-DE</LANGUAGE>"
            )
            try fixture.writeInstallWIM(entries: [entry])
            #expect(throws: WindowsMediaInspectionError.incompleteInstallMetadata) { try fixture.inspect() }
        }
    }

    @Test("An explicitly selected multilingual default is retained")
    func explicitMultilingualDefault() throws {
        try withMedia { fixture in
            let entry = fixture.image(1).replacingOccurrences(
                of: "<LANGUAGE>en-US</LANGUAGE><DEFAULT>en-US</DEFAULT>",
                with: "<LANGUAGE>en-US</LANGUAGE><LANGUAGE>de-DE</LANGUAGE><DEFAULT>de-DE</DEFAULT>"
            )
            try fixture.writeInstallWIM(entries: [entry])
            #expect(try fixture.inspect().descriptor.metadata.language == "de-DE")
        }
    }

    @Test("Server or pre-Windows-10 images are not mislabeled as a supported client", arguments: [true, false])
    func unsupportedWindowsGeneration(server: Bool) throws {
        try withMedia { fixture in
            try fixture.writeInstallWIM(entries: [fixture.image(1, installationType: server ? "Server" : "Client",
                                                               major: server ? 10 : 6)])
            #expect(throws: WindowsMediaInspectionError.unsupportedWindowsVersion) { try fixture.inspect() }
        }
    }

    @Test("A 32-bit outer setup launcher is allowed on otherwise x64 media")
    func i386OuterLauncher() throws {
        try withMedia { fixture in
            try fixture.pe(machine: 0x14C).write(to: fixture.file("setup.exe"))
            let result = try fixture.inspect()
            #expect(result.descriptor.metadata.build == 26_300)
            #expect(result.bootWIM.bootImage?.architecture == .x86_64)
        }
    }

    @Test("An incompatible SetupHost or EFI loader is rejected", arguments: ["sources/setuphost.exe", "efi/boot/bootx64.efi"])
    func wrongExecutableArchitecture(path: String) throws {
        try withMedia { fixture in
            try fixture.pe(machine: 0x14C, subsystem: path.hasSuffix(".efi") ? 10 : 2).write(to: fixture.file(path))
            #expect(throws: WindowsMediaInspectionError.invalidPortableExecutable(path)) { try fixture.inspect() }
        }
    }

    @Test("Windows boot application and EFI application loader subsystems are both accepted", arguments: [UInt16(10), 16])
    func efiSubsystem(subsystem: UInt16) throws {
        try withMedia { fixture in
            try fixture.pe(subsystem: subsystem).write(to: fixture.file("efi/boot/bootx64.efi"))
            #expect(try fixture.inspect().supportedFirmware.contains(.uefiX64))
        }
    }

    @Test("Windows EFI applications may carry IMAGE_FILE_DLL without admitting Setup DLLs")
    func windowsEFIDLLCharacteristic() throws {
        try withMedia { fixture in
            var loader = fixture.pe(subsystem: 10)
            // The selected 26H2 media's bootx64.efi uses characteristics 0x2022.
            fixture.put(0x2022, at: 0x96, bytes: 2, in: &loader)
            try loader.write(to: fixture.file("efi/boot/bootx64.efi"))
            let result = try fixture.inspect()
            #expect(result.supportedFirmware.contains(.uefiX64))
            var setupDLL = fixture.pe()
            fixture.put(0x2022, at: 0x96, bytes: 2, in: &setupDLL)
            try setupDLL.write(to: fixture.file("sources/setuphost.exe"))
            #expect(throws: WindowsMediaInspectionError.invalidPortableExecutable("sources/setuphost.exe")) {
                try fixture.inspect()
            }
        }
    }

    @Test("Malformed PE headers, section bounds and non-executable entry points fail closed", arguments: [0, 1, 2, 3, 4, 5, 6])
    func invalidExecutableStructure(kind: Int) throws {
        try withMedia { fixture in
            var data = fixture.pe()
            switch kind {
            case 0: data[0] = 0
            case 1: fixture.put(UInt64.max, at: 0x3C, bytes: 4, in: &data)
            case 2: fixture.put(0x10B, at: 0x98, bytes: 2, in: &data)
            case 3: fixture.put(1_024, at: 0x188 + 20, bytes: 4, in: &data)
            case 4: fixture.put(0x4000_0040, at: 0x188 + 36, bytes: 4, in: &data)
            case 5: fixture.put(0x1F00, at: 0x98 + 16, bytes: 4, in: &data)
            default: data.removeLast()
            }
            try data.write(to: fixture.file("sources/setuphost.exe"))
            #expect(throws: WindowsMediaInspectionError.invalidPortableExecutable("sources/setuphost.exe")) {
                try fixture.inspect()
            }
        }
    }

    @Test("Every required boot/setup file must exist", arguments: ["sources/boot.wim", "boot/bcd", "boot/boot.sdi", "sources/setuphost.exe", "setup.exe", "efi/boot/bootx64.efi"])
    func missingRequiredAsset(path: String) throws {
        try withMedia { fixture in
            try FileManager.default.removeItem(at: fixture.file(path))
            #expect(throws: WindowsMediaInspectionError.missingRequiredFile(path)) { try fixture.inspect() }
        }
    }

    @Test("A leaf symlink cannot borrow an executable's valid metadata and digest")
    func leafSymbolicLink() throws {
        try withMedia { fixture in
            let host = fixture.file("sources/setuphost.exe")
            try FileManager.default.removeItem(at: host)
            try FileManager.default.createSymbolicLink(at: host, withDestinationURL: fixture.file("setup.exe"))
            #expect(throws: WindowsMediaInspectionError.unsafePath("sources/setuphost.exe")) { try fixture.inspect() }
        }
    }

    @Test("A parent symlink cannot redirect a whole sources directory")
    func ancestorSymbolicLink() throws {
        try withMedia { fixture in
            let sources = fixture.file("sources")
            let alternate = fixture.root.deletingLastPathComponent().appendingPathComponent("alternate-sources")
            try FileManager.default.moveItem(at: sources, to: alternate)
            try FileManager.default.createSymbolicLink(at: sources, withDestinationURL: alternate)
            #expect(throws: WindowsMediaInspectionError.unsafePath("sources/install.wim")) { try fixture.inspect() }
        }
    }

    @Test("A symlinked mount root is not accepted")
    func symbolicRoot() throws {
        try withMedia { fixture in
            let alias = fixture.root.deletingLastPathComponent().appendingPathComponent("root-alias")
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: fixture.root)
            #expect(throws: WindowsMediaInspectionError.unsafePath("media root")) {
                try WindowsMediaInspector.inspect(mountedAt: alias, isoSHA256: fixture.isoSHA256,
                                                   isoByteCount: fixture.isoByteCount)
            }
        }
    }

    @Test("Cancellation remains a cancellation rather than partial successful inspection")
    func cancelledInspection() throws {
        try withMedia { fixture in
            #expect(throws: CancellationError.self) {
                try WindowsMediaInspector.inspect(mountedAt: fixture.root, isoSHA256: fixture.isoSHA256,
                                                   isoByteCount: fixture.isoByteCount,
                                                   interruptionCheck: { throw CancellationError() })
            }
        }
    }

    @Test("Source identity must be a complete lowercase SHA-256 and a positive byte count", arguments: [0, 1, 2])
    func invalidSourceIdentity(kind: Int) throws {
        try withMedia { fixture in
            #expect(throws: WindowsMediaInspectionError.invalidSourceIdentity) {
                try WindowsMediaInspector.inspect(mountedAt: fixture.root,
                                                   isoSHA256: kind == 0 ? "partial" : (kind == 1 ? String(repeating: "A", count: 64) : fixture.isoSHA256),
                                                   isoByteCount: kind == 2 ? 0 : fixture.isoByteCount)
            }
        }
    }

    @Test("Inspected metadata survives encoding and resolves only through the generic recipe")
    func inspectionEvidenceRoundTrip() throws {
        try withMedia { fixture in
            let inspection = try fixture.inspect()
            let evidence = try #require(inspection.descriptor.metadata.inspectedSource)
            #expect(evidence.version == 1)
            #expect(evidence.isoSHA256 == fixture.isoSHA256)
            #expect(evidence.isoByteCount == fixture.isoByteCount)
            #expect(evidence.inspectionSHA256.count == 64)
            #expect(evidence.requiredFiles == inspection.descriptor.requiredFiles)
            var image = inspectedImage(inspection, fixture: fixture)
            let encoded = try JSONEncoder().encode(image.classification.windowsMedia)
            image.classification.windowsMedia = try JSONDecoder().decode(WindowsMediaMetadata.self, from: encoded)
            let resolved = try #require(WindowsMediaQualificationResolver.resolve(image: image))
            #expect(resolved.isInspectedSource)
            #expect(resolved.metadata == inspection.descriptor.metadata)
            #expect(resolved.requiredFiles == inspection.descriptor.requiredFiles)
            try resolved.validateMountedLayout(at: fixture.root)
        }
    }

    @Test("Old metadata decodes without inspection evidence and keeps its exact historical recipe")
    func historicalMetadataRemainsCompatible() throws {
        let historical = try #require(WindowsMediaQualificationCatalog.builtIn.first)
        let encoded = try JSONEncoder().encode(historical.metadata)
        let object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(object["inspectedSource"] == nil)
        #expect(object["bootBuild"] == nil)
        #expect(object["bootServicingBuild"] == nil)
        let decoded = try JSONDecoder().decode(WindowsMediaMetadata.self, from: encoded)
        #expect(decoded.inspectedSource == nil)
        #expect(decoded.bootBuild == nil)
        #expect(decoded.bootServicingBuild == nil)
        #expect(!decoded.supportsSetupDriverDelivery)
        #expect(decoded == historical.metadata)
        let classification = historical.classification()
        #expect(classification.recipeID == "org.pxestudio.windows11.ltsc2024")
        #expect(classification.supportedFirmware == [.bios, .uefiX64])
        let image = ManagedBootImage(id: UUID(), originalFilename: "historical.iso", storedFilename: "historical.iso",
                                     byteCount: historical.isoByteCount, sha256: historical.isoSHA256,
                                     importedAt: Date(), classification: classification, state: .ready)
        let resolved = try #require(WindowsMediaQualificationResolver.resolve(image: image))
        #expect(resolved == historical)
        #expect(!resolved.isInspectedSource)
    }

    @Test("Legacy inspected metadata preserves ordinary source validation without granting driver capability")
    func legacyInspectionShapeRemainsUsable() throws {
        try withMedia { fixture in
            let fresh = try fixture.inspect()
            var image = inspectedImage(fresh, fixture: fixture)
            var legacy = fresh.descriptor.metadata
            legacy.bootBuild = nil
            legacy.bootServicingBuild = nil
            legacy.inspectedSource = try WindowsMediaQualificationResolver.recordInspection(
                metadata: legacy, isoSHA256: fixture.isoSHA256, isoByteCount: fixture.isoByteCount,
                requiredFiles: fresh.descriptor.requiredFiles, supportedFirmware: fresh.supportedFirmware
            )
            let legacyData = try JSONEncoder().encode(legacy)
            let decodedObject = try JSONSerialization.jsonObject(with: legacyData)
            let object = try #require(decodedObject as? [String: Any])
            #expect(object["bootBuild"] == nil)
            #expect(object["bootServicingBuild"] == nil)
            image.classification.windowsMedia = try JSONDecoder().decode(WindowsMediaMetadata.self, from: legacyData)
            let resolved = try #require(WindowsMediaQualificationResolver.resolve(image: image))
            try resolved.validateMountedLayout(at: fixture.root)
            #expect(!resolved.metadata.supportsSetupDriverDelivery)
            #expect(resolved.metadata.bootBuild == nil)
            #expect(resolved.metadata.inspectedSource == legacy.inspectedSource)
        }
    }

    @Test("Changed source, metadata, file binding or publication claims cannot resolve inspected evidence",
          arguments: EvidenceTampering.allCases)
    func tamperedInspectionIsRejected(change: EvidenceTampering) throws {
        try withMedia { fixture in
            var image = inspectedImage(try fixture.inspect(), fixture: fixture)
            switch change {
            case .sourceSHA: image.sha256 = String(repeating: "c", count: 64)
            case .sourceSize: image.byteCount += 1
            case .sourceRecord: image.sourceIntegrity = nil
            case .build: image.classification.windowsMedia?.build += 1
            case .bootBuild: image.classification.windowsMedia?.bootBuild = 26_101
            case .bootServicingBuild: image.classification.windowsMedia?.bootServicingBuild = 9_458
            case .edition: image.classification.windowsMedia?.editions[0] = "Invented edition"
            case .bootIndex: image.classification.windowsMedia?.bootIndex = 1
            case .fingerprint: image.classification.windowsMedia?.inspectedSource?.inspectionSHA256 = String(repeating: "0", count: 64)
            case .evidenceVersion: image.classification.windowsMedia?.inspectedSource?.version = 2
            case .setupHostHash:
                let index = try #require(image.classification.windowsMedia?.inspectedSource?.requiredFiles.firstIndex {
                    $0.relativePath == "sources/setuphost.exe"
                })
                image.classification.windowsMedia?.inspectedSource?.requiredFiles[index].sha256 = String(repeating: "0", count: 64)
            case .recipe: image.classification.recipeID = "org.pxestudio.windows11.ltsc2024"
            case .secureBoot: image.classification.supportedFirmware.insert(.secureBootX64)
            case .missingEvidence: image.classification.windowsMedia?.inspectedSource = nil
            }
            #expect(WindowsMediaQualificationResolver.resolve(image: image) == nil)
        }
    }

    @Test("Mounted source validation detects setup byte changes and changed installation facts",
          arguments: [true, false])
    func mountedBindingRequiresFreshSourceFacts(changeSetup: Bool) throws {
        try withMedia { fixture in
            let image = inspectedImage(try fixture.inspect(), fixture: fixture)
            let resolved = try #require(WindowsMediaQualificationResolver.resolve(image: image))
            if changeSetup {
                var setup = try Data(contentsOf: fixture.file("sources/setuphost.exe"))
                setup[513] = 0x90 // Preserve PE structure while changing content identity.
                try setup.write(to: fixture.file("sources/setuphost.exe"))
            } else {
                try fixture.writeInstallWIM(entries: [fixture.image(1, build: 26_301)])
            }
            #expect(throws: ServiceError.self) { try resolved.validateMountedLayout(at: fixture.root) }
        }
    }

    @Test("Readiness admits source-bound generic Windows and rejects stale or missing evidence")
    func inspectedWindowsReadinessRequiresCompleteBinding() throws {
        try withMedia { fixture in
            let libraryRoot = fixture.root.deletingLastPathComponent().appendingPathComponent("ReadyLibrary", isDirectory: true)
            let sourceBytes = Data(repeating: 0x49, count: 64 * 1_024)
            let sourceSHA = digest(sourceBytes)
            let inspection = try WindowsMediaInspector.inspect(
                mountedAt: fixture.root, isoSHA256: sourceSHA, isoByteCount: Int64(sourceBytes.count)
            )
            var image = ManagedBootImage(
                id: UUID(), originalFilename: "unlisted.iso", storedFilename: "source.iso",
                byteCount: Int64(sourceBytes.count), sha256: sourceSHA, importedAt: Date(),
                classification: inspection.descriptor.classification(
                    recipeID: WindowsMediaQualificationResolver.inspectedRecipeID,
                    family: .windows11, supportedFirmware: inspection.supportedFirmware
                ), state: .actionRequired, sourceIntegrityState: .verified,
                sourceIntegrity: .init(byteCount: Int64(sourceBytes.count), sha256: sourceSHA)
            )
            let source = libraryRoot.appendingPathComponent("Images/source.iso")
            try FileManager.default.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
            try sourceBytes.write(to: source)
            let assetRoot = libraryRoot.appendingPathComponent("Assets/\(image.id.uuidString)")
            for path in image.classification.requiredRelativePaths {
                let destination = assetRoot.appendingPathComponent(path)
                try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: fixture.file(path), to: destination)
            }
            let endpoint = try PXECore.HTTPServerEndpoint(address: PXECore.IPv4Address("192.0.2.1"), port: 8080)
            let validator = BootReadinessValidator()
            let ready = validator.assess(image: image, libraryRoot: libraryRoot, endpoint: endpoint, requireRecordedIntegrity: false)
            try #require(ready.isReady, Comment(rawValue: ready.message ?? "Expected complete inspected-source readiness"))
            image.sourceIntegrity = ready.sourceIntegrity
            image.extractedAssetIntegrity = ready.assetIntegrity
            image.extractedAssetIntegrityState = .verified
            #expect(validator.assess(image: image, libraryRoot: libraryRoot, endpoint: endpoint, requireRecordedIntegrity: true).isReady)

            var changedFacts = image
            changedFacts.classification.windowsMedia?.build += 1
            #expect(!validator.assess(image: changedFacts, libraryRoot: libraryRoot, endpoint: endpoint, requireRecordedIntegrity: true).isReady)
            var rebound = image
            rebound.sha256 = String(repeating: "c", count: 64)
            rebound.sourceIntegrity?.sha256 = String(repeating: "c", count: 64)
            #expect(!validator.assess(image: rebound, libraryRoot: libraryRoot, endpoint: endpoint, requireRecordedIntegrity: true).isReady)
            var unbound = image
            unbound.classification.windowsMedia?.inspectedSource = nil
            #expect(!validator.assess(image: unbound, libraryRoot: libraryRoot, endpoint: endpoint, requireRecordedIntegrity: true).isReady)
            try Data(repeating: 0x44, count: sourceBytes.count).write(to: source)
            #expect(!validator.assess(image: image, libraryRoot: libraryRoot, endpoint: endpoint, requireRecordedIntegrity: true).isReady)
            try sourceBytes.write(to: source)

            // Establish a complete Linux fixture before changing only its tier,
            // so this checks that the Windows exception stays narrowly scoped.
            var linuxRecipe = try #require(PXECore.BootRecipeManifest.builtIn.recipes.first { $0.id == "org.pxestudio.ubuntu.lts" })
            var linux = image
            linux.classification = ISOClassification(
                family: .ubuntu, displayName: "Ubuntu 24.04.4", version: "24.04.4", architecture: .x86_64,
                supportedFirmware: [.bios, .uefiX64], requiredRelativePaths: ["casper/vmlinuz", "casper/initrd"],
                recipeID: linuxRecipe.id, kernelArguments: linuxRecipe.kernelArguments
            )
            for path in linux.classification.requiredRelativePaths {
                let destination = assetRoot.appendingPathComponent(path)
                try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data("synthetic-linux-asset".utf8).write(to: destination)
            }
            let linuxReady = BootReadinessValidator(manifest: .init(recipes: [linuxRecipe]))
                .assess(image: linux, libraryRoot: libraryRoot, endpoint: endpoint, requireRecordedIntegrity: false)
            try #require(linuxReady.isReady, Comment(rawValue: linuxReady.message ?? "Expected complete Linux fixture"))
            linuxRecipe.readinessTier = .experimental
            #expect(!BootReadinessValidator(manifest: .init(recipes: [linuxRecipe]))
                .assess(image: linux, libraryRoot: libraryRoot, endpoint: endpoint, requireRecordedIntegrity: false).isReady)
        }
    }

    enum EvidenceTampering: CaseIterable, Sendable {
        case sourceSHA, sourceSize, sourceRecord, build, bootBuild, bootServicingBuild, edition, bootIndex, fingerprint,
             evidenceVersion, setupHostHash, recipe, secureBoot, missingEvidence
    }

    private func inspectedImage(_ inspection: WindowsMediaInspection, fixture: MediaFixture) -> ManagedBootImage {
        let classification = inspection.descriptor.classification(
            recipeID: WindowsMediaQualificationResolver.inspectedRecipeID,
            family: inspection.descriptor.metadata.build >= 22_000 ? .windows11 : .windows10,
            supportedFirmware: inspection.supportedFirmware
        )
        return ManagedBootImage(id: UUID(), originalFilename: "unlisted.iso", storedFilename: "unlisted.iso",
                                byteCount: fixture.isoByteCount, sha256: fixture.isoSHA256, importedAt: Date(),
                                classification: classification, state: .actionRequired,
                                sourceIntegrityState: .verified,
                                sourceIntegrity: .init(byteCount: fixture.isoByteCount, sha256: fixture.isoSHA256))
    }

    private func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    private func withMedia(_ test: (MediaFixture) throws -> Void) throws {
        let parent = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("WindowsMediaInspector-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: parent) }
        let fixture = MediaFixture(root: parent.appendingPathComponent("misleading-windows10-arm64-name", isDirectory: true))
        try fixture.prepare()
        try test(fixture)
    }

    private struct MediaFixture {
        let root: URL
        let isoSHA256 = String(repeating: "b", count: 64)
        let isoByteCount: Int64 = 10_000_000

        func file(_ path: String) -> URL { root.appendingPathComponent(path) }
        func inspect() throws -> WindowsMediaInspection {
            try WindowsMediaInspector.inspect(mountedAt: root, isoSHA256: isoSHA256, isoByteCount: isoByteCount)
        }

        func prepare() throws {
            for path in ["sources", "boot", "efi/boot"] {
                try FileManager.default.createDirectory(at: file(path), withIntermediateDirectories: true)
            }
            try Data("synthetic-bcd".utf8).write(to: file("boot/bcd"))
            try Data("synthetic-sdi".utf8).write(to: file("boot/boot.sdi"))
            try pe().write(to: file("setup.exe"))
            try pe().write(to: file("sources/setuphost.exe"))
            try pe(subsystem: 10).write(to: file("efi/boot/bootx64.efi"))
            try writeBootWIM()
            try writeInstallWIM(entries: [image(1), image(2, name: "Windows 11 IoT Enterprise", edition: "IoTEnterprise")])
        }

        func writeBootWIM(bootIndex: Int = 2, architecture: UInt16 = 9,
                          installationType: String = "WindowsPE", major: UInt32 = 10,
                          build: UInt32 = 26_100, servicingBuild: UInt32 = 9_457) throws {
            let entries = [
                image(1, name: "Windows PE (amd64)", architecture: architecture, edition: "WindowsPE",
                      installationType: installationType, major: major, build: build, servicingBuild: servicingBuild),
                image(2, name: "Windows Setup (amd64)", architecture: architecture, edition: "WindowsPE",
                      installationType: installationType, major: major, build: build, servicingBuild: servicingBuild),
            ]
            try wim(entries: entries, bootIndex: bootIndex).write(to: file("sources/boot.wim"))
        }

        func writeInstallWIM(entries: [String]) throws {
            try wim(entries: entries).write(to: file("sources/install.wim"))
        }

        func image(_ index: Int, name: String = "Windows 11 Enterprise", architecture: UInt16 = 9,
                   edition: String = "Enterprise", installationType: String = "Client", major: UInt32 = 10,
                   build: UInt32 = 26_300, servicingBuild: UInt32 = 9_457, language: String = "en-US") -> String {
            """
            <IMAGE INDEX="\(index)"><NAME>\(name)</NAME><WINDOWS><ARCH>\(architecture)</ARCH>
            <EDITIONID>\(edition)</EDITIONID><INSTALLATIONTYPE>\(installationType)</INSTALLATIONTYPE>
            <LANGUAGES><LANGUAGE>\(language)</LANGUAGE><DEFAULT>\(language)</DEFAULT></LANGUAGES>
            <VERSION><MAJOR>\(major)</MAJOR><MINOR>0</MINOR><BUILD>\(build)</BUILD><SPBUILD>\(servicingBuild)</SPBUILD></VERSION>
            </WINDOWS></IMAGE>
            """
        }

        func wim(entries: [String], bootIndex: Int = 0) throws -> Data {
            var xml = Data([0xFF, 0xFE])
            xml.append(try #require(("<WIM>" + entries.joined() + "</WIM>").data(using: .utf16LittleEndian)))
            var header = Data(repeating: 0, count: 208)
            header.replaceSubrange(0..<8, with: [0x4D, 0x53, 0x57, 0x49, 0x4D, 0, 0, 0])
            put(208, at: 8, bytes: 4, in: &header)
            put(0x10D00, at: 12, bytes: 4, in: &header)
            put(1, at: 40, bytes: 2, in: &header)
            put(1, at: 42, bytes: 2, in: &header)
            put(UInt64(entries.count), at: 44, bytes: 4, in: &header)
            put(UInt64(bootIndex), at: 120, bytes: 4, in: &header)
            put(UInt64(xml.count), at: 72, bytes: 7, in: &header)
            header[79] = 0x02
            put(208, at: 80, bytes: 8, in: &header)
            put(UInt64(xml.count), at: 88, bytes: 8, in: &header)
            header.append(xml)
            return header
        }

        /// A minimal structurally valid PE fixture, not a runnable executable.
        func pe(machine: UInt16 = 0x8664, subsystem: UInt16 = 2) -> Data {
            var data = Data(repeating: 0, count: 1_024)
            data[0] = 0x4D
            data[1] = 0x5A
            put(0x80, at: 0x3C, bytes: 4, in: &data)
            data.replaceSubrange(0x80..<0x84, with: [0x50, 0x45, 0, 0])
            put(UInt64(machine), at: 0x84, bytes: 2, in: &data)
            put(1, at: 0x86, bytes: 2, in: &data)
            let optionalSize = machine == 0x8664 ? 240 : 224
            put(UInt64(optionalSize), at: 0x94, bytes: 2, in: &data)
            put(0x22, at: 0x96, bytes: 2, in: &data)
            put(machine == 0x8664 ? 0x20B : 0x10B, at: 0x98, bytes: 2, in: &data)
            put(0x1000, at: 0x98 + 16, bytes: 4, in: &data)
            put(0x1000, at: 0x98 + 32, bytes: 4, in: &data)
            put(0x200, at: 0x98 + 36, bytes: 4, in: &data)
            put(0x2000, at: 0x98 + 56, bytes: 4, in: &data)
            put(0x200, at: 0x98 + 60, bytes: 4, in: &data)
            put(UInt64(subsystem), at: 0x98 + 68, bytes: 2, in: &data)
            put(16, at: 0x98 + (machine == 0x8664 ? 108 : 92), bytes: 4, in: &data)
            let section = 0x98 + optionalSize
            put(0x200, at: section + 8, bytes: 4, in: &data)
            put(0x1000, at: section + 12, bytes: 4, in: &data)
            put(0x200, at: section + 16, bytes: 4, in: &data)
            put(0x200, at: section + 20, bytes: 4, in: &data)
            put(0x6000_0020, at: section + 36, bytes: 4, in: &data)
            data[512] = 0xC3
            return data
        }

        func put(_ value: UInt64, at offset: Int, bytes: Int, in data: inout Data) {
            for index in 0..<bytes { data[offset + index] = UInt8(truncatingIfNeeded: value >> (index * 8)) }
        }
    }
}
