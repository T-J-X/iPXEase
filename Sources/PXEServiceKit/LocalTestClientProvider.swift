import CryptoKit
import Darwin
import Foundation
import PXECore
import Security

public enum LocalTestClientProviderError: Error, Sendable, Equatable, LocalizedError {
    case unavailable(String), invalidManifest(String), changedAsset(String), unsupportedFirmware, invalidArguments
    public var errorDescription: String? {
        switch self {
        case .unavailable(let reason), .invalidManifest(let reason), .changedAsset(let reason): reason
        case .unsupportedFirmware: "The reviewed local-test provider does not include this firmware."
        case .invalidArguments: "The local-test resource or network configuration is invalid."
        }
    }
}

/// A reviewed manifest is bound by a separate trusted configuration digest. A manifest
/// cannot grant itself authority by declaring hashes of whatever happens to be installed.
public struct LocalTestClientProviderManifest: Codable, Sendable, Equatable {
    public struct Asset: Codable, Sendable, Equatable {
        public var path: String
        public var byteCount: Int64
        public var sha256: String
        public var sourceURL: String
        public var license: String
        public var codeDirectoryHashHex: String?
        public var linkedLibraries: [String]
        public var runPaths: [String]
    }
    public struct Firmware: Codable, Sendable, Equatable {
        public var mode: FirmwareMode
        public var networkROM: Asset
        public var bios: Asset?
        public var uefiCode: Asset?
        public var uefiVariablesTemplate: Asset?
        /// Review records the matching CODE/VARS family; size alone is not compatibility proof.
        public var matchingPairIdentity: String?
    }
    public var schemaVersion: Int
    public var version: String
    public var machine: String
    public var networkDevice: String
    public var hostArchitecture: String
    public var executable: Asset
    public var libraries: [Asset]
    public var firmware: [Firmware]
}

public struct ValidatedLocalTestClientProvider: Sendable, Equatable {
    public let providerIdentitySHA256: String
    public let executableURL: URL
    public let executableSHA256: String
    public let codeDirectoryHashHex: String
    public let guardianURL: URL
    public let guardianSHA256: String
    public let guardianCodeDirectoryHashHex: String
    public let version: String
    public let machine: String
    public let hostArchitecture: String
    public let biosURL: URL?
    public let networkROMURL: URL
    public let networkROMSHA256: String
    public let uefiCodeURL: URL?
    public let uefiVariablesTemplateURL: URL?
    public let uefiVariablesTemplateSHA256: String?
    let selectedFirmware: FirmwareMode
    let source: LocalTestClientProvider

    /// Repeats descriptor and static-code checks after preparation, immediately before Execute.
    public func revalidateBindings() throws {
        let current = try source.validate(firmware: selectedFirmware)
        guard current == self else {
            throw LocalTestClientProviderError.changedAsset("The local-test provider changed during preparation.")
        }
    }
}

public struct LocalTestClientProvider: Sendable, Equatable {
    public let manifestURL: URL
    public let expectedManifestSHA256: String
    public let trustedGuardianURL: URL
    public let trustedGuardianSHA256: String
    public let trustedGuardianCodeDirectoryHashHex: String

    public init(manifestURL: URL, expectedManifestSHA256: String,
                trustedGuardianURL: URL, trustedGuardianSHA256: String,
                trustedGuardianCodeDirectoryHashHex: String) {
        self.manifestURL = manifestURL
        self.expectedManifestSHA256 = expectedManifestSHA256
        self.trustedGuardianURL = trustedGuardianURL
        self.trustedGuardianSHA256 = trustedGuardianSHA256
        self.trustedGuardianCodeDirectoryHashHex = trustedGuardianCodeDirectoryHashHex
    }

    /// Only an actually validated application resource seal can supply production pins.
    /// Missing optional configuration has a useful unavailable state; it never guesses Homebrew pins.
    public static func bundledConfiguration(bundle: Bundle = .main) throws -> Self {
        let current = try XPCStaticCodeInspector.currentIdentity()
        let bundleIdentity = try XPCStaticCodeInspector.identity(at: bundle.bundleURL)
        guard current.identifier == XPCPeerIdentityContract.applicationIdentifier,
              current == bundleIdentity, !current.isLinkerSigned else {
            throw LocalTestClientProviderError.unavailable("Local Test Boot requires the paired IPXease application.")
        }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(bundle.bundleURL as CFURL, [], &code) == errSecSuccess,
              let code, SecStaticCodeCheckValidity(code,
                SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode),
                nil) == errSecSuccess else {
            throw LocalTestClientProviderError.unavailable("The IPXease application resource seal failed validation.")
        }
        let configURL = bundle.bundleURL.appendingPathComponent("Contents/Resources/ThirdParty/local-test-client/provider-configuration.json")
        struct Configuration: Decodable {
            var schemaVersion: Int
            var manifestPath: String
            var manifestSHA256: String
            var guardianSHA256: String
            var guardianCodeDirectoryHashHex: String
        }
        do {
            let configFile = try LocalTestClientPinnedFile.open(configURL, maximumBytes: 64 * 1_024)
            defer { configFile.close() }
            let data = try configFile.readAll(maximumBytes: 64 * 1_024)
            let configuration = try JSONDecoder().decode(Configuration.self, from: data)
            guard configuration.schemaVersion == 1,
                  isHex(configuration.manifestSHA256, count: 64),
                  isHex(configuration.guardianSHA256, count: 64),
                  isCodeHash(configuration.guardianCodeDirectoryHashHex) else {
                throw LocalTestClientProviderError.invalidManifest("The reviewed local-test configuration is invalid.")
            }
            let guardian = bundle.bundleURL.appendingPathComponent("Contents/MacOS/IPXeaseLocalTestSupervisor")
            let manifest: URL
            if configuration.manifestPath.hasPrefix("/") {
                manifest = URL(fileURLWithPath: configuration.manifestPath)
                try requirePrivateManifestParent(manifest)
            } else {
                guard !configuration.manifestPath.isEmpty,
                      configuration.manifestPath.split(separator: "/", omittingEmptySubsequences: false)
                        .allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
                    throw LocalTestClientProviderError.invalidManifest("The provider manifest location is invalid.")
                }
                manifest = bundle.bundleURL.appendingPathComponent("Contents/Resources/" + configuration.manifestPath)
            }
            try configFile.verifyBinding()
            return Self(manifestURL: manifest, expectedManifestSHA256: configuration.manifestSHA256,
                        trustedGuardianURL: guardian, trustedGuardianSHA256: configuration.guardianSHA256,
                        trustedGuardianCodeDirectoryHashHex: configuration.guardianCodeDirectoryHashHex)
        } catch LocalTestClientProviderError.unavailable {
            throw LocalTestClientProviderError.unavailable("Prepare the reviewed Local Test Boot provider in Settings. Its optional provider configuration is missing.")
        }
    }

    public func validate(firmware: FirmwareMode) throws -> ValidatedLocalTestClientProvider {
        let deadline = ContinuousClock().now.advanced(by: .seconds(30))
        guard getuid() != 0, geteuid() != 0, Self.isHex(expectedManifestSHA256, count: 64),
              Self.isHex(trustedGuardianSHA256, count: 64),
              Self.isCodeHash(trustedGuardianCodeDirectoryHashHex) else {
            throw LocalTestClientProviderError.invalidManifest("Local Test Boot requires a reviewed provider and an unprivileged operator.")
        }
        let manifestFile = try LocalTestClientPinnedFile.open(manifestURL, maximumBytes: 64 * 1_024)
        defer { manifestFile.close() }
        let manifestData = try manifestFile.readAll(maximumBytes: 64 * 1_024)
        guard Self.digest(manifestData) == expectedManifestSHA256 else {
            throw LocalTestClientProviderError.changedAsset("The reviewed local-test provider manifest changed.")
        }
        let manifest = try JSONDecoder().decode(LocalTestClientProviderManifest.self, from: manifestData)
        try Self.validateManifest(manifest)
        guard let selected = manifest.firmware.first(where: { $0.mode == firmware }) else {
            throw LocalTestClientProviderError.unsupportedFirmware
        }
        var files: [LocalTestClientPinnedFile] = []
        defer { files.forEach { $0.close() } }
        func verify(_ asset: LocalTestClientProviderManifest.Asset, executable: Bool = false) throws -> LocalTestClientPinnedFile {
            try Task.checkCancellation()
            let file = try LocalTestClientPinnedFile.open(URL(fileURLWithPath: asset.path), maximumBytes: asset.byteCount)
            files.append(file)
            try file.verify(byteCount: asset.byteCount, digest: asset.sha256, deadline: deadline, executable: executable)
            if let codeHash = asset.codeDirectoryHashHex {
                try Self.verifyStaticCode(URL(fileURLWithPath: asset.path), expectedCDHash: codeHash)
            }
            return file
        }
        let executable = try verify(manifest.executable, executable: true)
        let mainImage = try LocalTestClientMachO.read(file: executable)
        guard mainImage.architectures.contains(manifest.hostArchitecture) else {
            throw LocalTestClientProviderError.changedAsset("QEMU does not contain the reviewed native host architecture.")
        }
        guard mainImage.libraries == Set(manifest.executable.linkedLibraries),
              mainImage.runPaths == Set(manifest.executable.runPaths) else {
            throw LocalTestClientProviderError.changedAsset("QEMU's runtime dependency declarations differ from the reviewed manifest.")
        }
        var libraryImages: [String: LocalTestClientMachO] = [:]
        for library in manifest.libraries {
            let image = try LocalTestClientMachO.read(file: verify(library))
            guard image.architectures.contains(manifest.hostArchitecture),
                  image.libraries == Set(library.linkedLibraries), image.runPaths == Set(library.runPaths) else {
                throw LocalTestClientProviderError.changedAsset("A QEMU runtime dependency differs from its reviewed identity.")
            }
            libraryImages[library.path] = image
        }
        try Self.validateDependencyClosure(manifest, mainImage: mainImage, images: libraryImages)
        _ = try verify(selected.networkROM)
        if let bios = selected.bios { _ = try verify(bios) }
        if let code = selected.uefiCode { _ = try verify(code) }
        if let variables = selected.uefiVariablesTemplate { _ = try verify(variables) }
        let guardian = try LocalTestClientPinnedFile.open(trustedGuardianURL, maximumBytes: 32 * 1_024 * 1_024)
        files.append(guardian)
        try guardian.verify(byteCount: nil, digest: trustedGuardianSHA256, deadline: deadline, executable: true)
        try Self.verifyStaticCode(trustedGuardianURL, expectedCDHash: trustedGuardianCodeDirectoryHashHex)
        let guardianImage = try LocalTestClientMachO.read(file: guardian)
        guard guardianImage.architectures.contains(manifest.hostArchitecture) else {
            throw LocalTestClientProviderError.changedAsset("The trusted local-test supervisor does not match this host architecture.")
        }
        try manifestFile.verifyBinding()
        for file in files { try file.verifyBinding() }
        return ValidatedLocalTestClientProvider(
            providerIdentitySHA256: expectedManifestSHA256,
            executableURL: URL(fileURLWithPath: manifest.executable.path), executableSHA256: manifest.executable.sha256,
            codeDirectoryHashHex: manifest.executable.codeDirectoryHashHex!,
            guardianURL: trustedGuardianURL, guardianSHA256: trustedGuardianSHA256,
            guardianCodeDirectoryHashHex: trustedGuardianCodeDirectoryHashHex,
            version: manifest.version, machine: manifest.machine, hostArchitecture: manifest.hostArchitecture,
            biosURL: selected.bios.map { URL(fileURLWithPath: $0.path) },
            networkROMURL: URL(fileURLWithPath: selected.networkROM.path),
            networkROMSHA256: selected.networkROM.sha256,
            uefiCodeURL: selected.uefiCode.map { URL(fileURLWithPath: $0.path) },
            uefiVariablesTemplateURL: selected.uefiVariablesTemplate.map { URL(fileURLWithPath: $0.path) },
            uefiVariablesTemplateSHA256: selected.uefiVariablesTemplate?.sha256,
            selectedFirmware: firmware, source: self)
    }

    static func validateManifest(_ manifest: LocalTestClientProviderManifest) throws {
        #if arch(arm64)
        let architecture = "arm64"
        #elseif arch(x86_64)
        let architecture = "x86_64"
        #else
        let architecture = "unsupported"
        #endif
        guard manifest.schemaVersion == 1, manifest.version == "11.1.2",
              manifest.machine == "pc-q35-11.1", manifest.networkDevice == "e1000e",
              manifest.hostArchitecture == architecture, manifest.libraries.count <= 128,
              !manifest.firmware.isEmpty, manifest.firmware.count <= 2,
              Set(manifest.firmware.map(\.mode)).count == manifest.firmware.count,
              let hash = manifest.executable.codeDirectoryHashHex, isCodeHash(hash) else {
            throw LocalTestClientProviderError.invalidManifest("The local-test provider version, machine, architecture or schema is not reviewed.")
        }
        let libraryPaths = manifest.libraries.map(\.path)
        guard Set(libraryPaths).count == libraryPaths.count, !libraryPaths.contains(manifest.executable.path) else {
            throw LocalTestClientProviderError.invalidManifest("The local-test dependency set is ambiguous.")
        }
        var assets = [manifest.executable] + manifest.libraries
        for firmware in manifest.firmware {
            assets.append(firmware.networkROM)
            switch firmware.mode {
            case .legacyBIOS:
                guard let bios = firmware.bios, firmware.uefiCode == nil,
                      firmware.uefiVariablesTemplate == nil else { throw LocalTestClientProviderError.invalidArguments }
                assets.append(bios)
            case .uefiX64:
                guard firmware.bios == nil, let code = firmware.uefiCode,
                      let variables = firmware.uefiVariablesTemplate,
                      let identity = firmware.matchingPairIdentity, !identity.isEmpty,
                      identity.utf8.count <= 256 else { throw LocalTestClientProviderError.invalidArguments }
                assets.append(contentsOf: [code, variables])
            }
        }
        var total: Int64 = 0
        for asset in assets {
            let url = URL(fileURLWithPath: asset.path)
            guard canonicalPath(url), asset.byteCount > 0, asset.byteCount <= 512 * 1_024 * 1_024,
                  isHex(asset.sha256, count: 64), let source = URL(string: asset.sourceURL),
                  source.scheme == "https", source.host != nil, !asset.license.isEmpty,
                  asset.license.utf8.count <= 512, asset.linkedLibraries.count <= 256,
                  asset.runPaths.count <= 32,
                  Set(asset.linkedLibraries).count == asset.linkedLibraries.count,
                  Set(asset.runPaths).count == asset.runPaths.count,
                  asset.codeDirectoryHashHex.map(isCodeHash) ?? true else {
                throw LocalTestClientProviderError.invalidManifest("A provider asset is missing its exact reviewed identity or provenance.")
            }
            total += asset.byteCount
            guard total <= 1_024 * 1_024 * 1_024 else { throw LocalTestClientProviderError.invalidManifest("The provider exceeds its bounded asset budget.") }
        }
    }

    private static func validateDependencyClosure(_ manifest: LocalTestClientProviderManifest,
                                                 mainImage: LocalTestClientMachO,
                                                 images: [String: LocalTestClientMachO]) throws {
        let executableDirectory = URL(fileURLWithPath: manifest.executable.path).deletingLastPathComponent()
        var visited = Set<String>()
        var pending = [(manifest.executable.path, mainImage, [String]())]
        while let (path, image, inheritedPaths) = pending.popLast() {
            guard visited.insert(path).inserted else { continue }
            let loader = URL(fileURLWithPath: path).deletingLastPathComponent()
            func expand(_ reference: String) -> String? {
                if reference.hasPrefix("/") { return reference }
                if reference.hasPrefix("@loader_path/") { return loader.appendingPathComponent(String(reference.dropFirst(13))).standardizedFileURL.path }
                if reference.hasPrefix("@executable_path/") { return executableDirectory.appendingPathComponent(String(reference.dropFirst(17))).standardizedFileURL.path }
                return nil
            }
            let runPaths = try image.runPaths.sorted().map { reference -> String in
                guard let result = expand(reference) else { throw LocalTestClientProviderError.invalidManifest("An unresolved QEMU runtime search path is not permitted.") }
                return result
            } + inheritedPaths
            for reference in image.libraries {
                if (reference.hasPrefix("/usr/lib/") || reference.hasPrefix("/System/Library/"))
                    && canonicalPath(URL(fileURLWithPath: reference)) { continue }
                let candidates: [String]
                if reference.hasPrefix("@rpath/") {
                    candidates = runPaths.map { URL(fileURLWithPath: $0).appendingPathComponent(String(reference.dropFirst(7))).path }
                } else if let expanded = expand(reference) { candidates = [expanded] }
                else { throw LocalTestClientProviderError.invalidManifest("A relative QEMU dependency cannot be resolved safely.") }
                let resolved = Set(candidates.compactMap { candidate -> String? in
                    var metadata = stat()
                    guard lstat(candidate, &metadata) == 0 else { return nil }
                    return URL(fileURLWithPath: candidate).resolvingSymlinksInPath().standardizedFileURL.path
                })
                guard resolved.count == 1, let actual = resolved.first, let dependency = images[actual] else {
                    throw LocalTestClientProviderError.changedAsset("A QEMU dependency is missing, ambiguous or outside the reviewed pinned closure.")
                }
                pending.append((actual, dependency, runPaths))
            }
        }
        guard Set(images.keys).isSubset(of: visited) else {
            throw LocalTestClientProviderError.invalidManifest("The manifest contains unused runtime libraries and is not an exact dependency closure.")
        }
    }

    static func verifyStaticCode(_ url: URL, expectedCDHash: String) throws {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess,
              let code, SecStaticCodeCheckValidity(code,
                SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures), nil) == errSecSuccess,
              try XPCStaticCodeInspector.identity(at: url).cdHash == expectedCDHash else {
            throw LocalTestClientProviderError.changedAsset("The local-test executable's code identity differs from its reviewed pin.")
        }
    }

    private static func requirePrivateManifestParent(_ url: URL) throws {
        var metadata = stat()
        guard lstat(url.deletingLastPathComponent().path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR, metadata.st_uid == getuid(),
              metadata.st_mode & 0o777 == 0o700 else {
            throw LocalTestClientProviderError.invalidManifest("An external provider manifest must be in the operator's private directory.")
        }
    }

    static func canonicalPath(_ url: URL) -> Bool {
        url.isFileURL && LocalTestClientPathValidation.absolute(url.path)
    }
    static func isHex(_ value: String, count: Int) -> Bool {
        value.utf8.count == count && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
    static func isCodeHash(_ value: String) -> Bool { isHex(value, count: 40) || isHex(value, count: 64) }
    static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
}

public struct LocalTestClientNetworkArguments: Sendable, Equatable {
    public var macAddress: String
    public var endpointURL: URL
    public init(macAddress: String, endpointURL: URL) { self.macAddress = macAddress; self.endpointURL = endpointURL }
}

public struct LocalTestClientResourceArguments: Sendable, Equatable {
    public var qmpSocketURL: URL
    public var serialLogURL: URL
    public var serialPipeBaseURL: URL
    public var variablesURL: URL?
    public var diskURL: URL?
    public init(qmpSocketURL: URL, serialLogURL: URL, serialPipeBaseURL: URL, variablesURL: URL? = nil, diskURL: URL? = nil) {
        self.qmpSocketURL = qmpSocketURL; self.serialLogURL = serialLogURL
        self.serialPipeBaseURL = serialPipeBaseURL
        self.variablesURL = variablesURL; self.diskURL = diskURL
    }
}

public enum LocalTestClientArguments {
    public static func build(provider: ValidatedLocalTestClientProvider, firmware: FirmwareMode,
                             network: LocalTestClientNetworkArguments, resources: LocalTestClientResourceArguments,
                             memoryMiB: Int, display: Bool) throws -> [String] {
        let macComponents = network.macAddress.split(separator: ":", omittingEmptySubsequences: false)
        let bytes = macComponents.compactMap { UInt8($0, radix: 16) }
        let paths = [network.endpointURL, resources.qmpSocketURL, resources.serialLogURL, resources.serialPipeBaseURL, provider.networkROMURL]
            + [resources.variablesURL, resources.diskURL, provider.biosURL, provider.uefiCodeURL,
               provider.uefiVariablesTemplateURL].compactMap { $0 }
        let resourcePaths = [resources.qmpSocketURL, resources.serialLogURL, resources.serialPipeBaseURL]
            + [resources.variablesURL, resources.diskURL].compactMap { $0 }
        guard firmware == provider.selectedFirmware, (512...65_536).contains(memoryMiB),
              macComponents.count == 6, macComponents.allSatisfy({ LocalTestClientProvider.isHex(String($0), count: 2) }),
              bytes.count == 6, network.macAddress.count == 17, bytes[0] & 1 == 0,
              bytes.contains(where: { $0 != 0 }), !bytes.allSatisfy({ $0 == 255 }),
              network.macAddress == network.macAddress.lowercased(),
              paths.allSatisfy({ LocalTestClientProvider.canonicalPath($0) && !$0.path.contains(",")
                  && !$0.path.contains("\n") && !$0.path.contains("\r") }),
              Set(paths.map(\.path)).count == paths.count,
              Set(resourcePaths.map({ $0.deletingLastPathComponent().path })).count == 1,
              resources.qmpSocketURL.path.utf8.count < 104,
              network.endpointURL.path.utf8.count < 104 else { throw LocalTestClientProviderError.invalidArguments }
        var result = ["-S", "-run-with", "exit-with-parent=on", "-machine", provider.machine,
                      "-accel", "tcg", "-cpu", "max", "-smp", "4", "-m", String(memoryMiB),
                      "-nodefaults", "-no-user-config", "-boot", "order=n,strict=on", "-vga", "std",
                      "-display", display ? "cocoa" : "none", "-monitor", "none",
                      "-qmp", "unix:\(resources.qmpSocketURL.path),server=on,wait=off",
                      "-serial", "pipe:\(resources.serialPipeBaseURL.path)",
                      "-netdev", "stream,id=ipxease-net,server=off,addr.type=unix,addr.path=\(network.endpointURL.path)",
                      "-device", "e1000e,netdev=ipxease-net,mac=\(network.macAddress),romfile=\(provider.networkROMURL.path)"]
        switch firmware {
        case .legacyBIOS:
            guard let bios = provider.biosURL, resources.variablesURL == nil else { throw LocalTestClientProviderError.invalidArguments }
            result += ["-bios", bios.path]
        case .uefiX64:
            guard let code = provider.uefiCodeURL, let variables = resources.variablesURL else {
                throw LocalTestClientProviderError.invalidArguments
            }
            result += ["-drive", "if=pflash,format=raw,unit=0,readonly=on,file=\(code.path)",
                       "-drive", "if=pflash,format=raw,unit=1,file=\(variables.path)"]
        }
        if let disk = resources.diskURL {
            result += ["-drive", "if=none,id=ipxease-disk,format=raw,file=\(disk.path)",
                       "-device", "ide-hd,drive=ipxease-disk,bus=ide.0"]
        }
        return result
    }
}

/// Every component is opened relative to the preceding descriptor with O_NOFOLLOW.
/// Retained directory/file receipts are rechecked after hashing and Security path checks.
final class LocalTestClientPinnedFile {
    private struct Binding { var fd: Int32; var parent: Int32; var name: String; var metadata: stat }
    private var descriptors: [Int32]
    private let bindings: [Binding]
    let descriptor: Int32
    let byteCount: Int64

    private init(descriptors: [Int32], bindings: [Binding], descriptor: Int32, byteCount: Int64) {
        self.descriptors = descriptors; self.bindings = bindings; self.descriptor = descriptor; self.byteCount = byteCount
    }
    deinit { close() }
    func close() { descriptors.reversed().forEach { Darwin.close($0) }; descriptors.removeAll() }

    static func open(_ url: URL, maximumBytes: Int64) throws -> LocalTestClientPinnedFile {
        guard LocalTestClientProvider.canonicalPath(url), maximumBytes > 0 else { throw failure(url) }
        var descriptors: [Int32] = []
        var bindings: [Binding] = []
        do {
            var parent = Darwin.open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
            guard parent >= 0 else { throw failure(url) }
            descriptors.append(parent)
            let components = url.pathComponents.dropFirst()
            for (index, name) in components.enumerated() {
                guard !name.isEmpty, name != ".", name != ".." else { throw failure(url) }
                let last = index == components.count - 1
                let fd = openat(parent, name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK | (last ? 0 : O_DIRECTORY))
                guard fd >= 0 else { throw failure(url) }
                descriptors.append(fd)
                var metadata = stat()
                guard fstat(fd, &metadata) == 0,
                      metadata.st_mode & S_IFMT == (last ? S_IFREG : S_IFDIR),
                      metadata.st_mode & 0o022 == 0 || !last,
                      !last || (metadata.st_nlink == 1 && metadata.st_size > 0 && metadata.st_size <= maximumBytes) else {
                    throw failure(url)
                }
                bindings.append(Binding(fd: fd, parent: parent, name: name, metadata: metadata))
                parent = fd
            }
            guard let last = bindings.last else { throw failure(url) }
            return LocalTestClientPinnedFile(descriptors: descriptors, bindings: bindings,
                                             descriptor: last.fd, byteCount: last.metadata.st_size)
        } catch { descriptors.reversed().forEach { Darwin.close($0) }; throw error }
    }

    func readAll(maximumBytes: Int) throws -> Data {
        guard byteCount <= maximumBytes else { throw LocalTestClientProviderError.invalidManifest("The provider record exceeds its bounded size.") }
        return try read(offset: 0, count: Int(byteCount))
    }
    func read(offset: Int64, count: Int) throws -> Data {
        guard offset >= 0, count >= 0, offset <= byteCount, Int64(count) <= byteCount - offset else {
            throw LocalTestClientProviderError.invalidManifest("A provider binary has invalid bounded offsets.")
        }
        var bytes = [UInt8](repeating: 0, count: count)
        var total = 0
        while total < count {
            try Task.checkCancellation()
            let readCount = bytes.withUnsafeMutableBytes { pread(descriptor, $0.baseAddress!.advanced(by: total), count - total, off_t(offset + Int64(total))) }
            if readCount < 0, errno == EINTR { continue }
            guard readCount > 0 else { throw LocalTestClientProviderError.changedAsset("A provider asset could not be read completely.") }
            total += readCount
        }
        return Data(bytes)
    }
    func verify(byteCount expectedBytes: Int64?, digest expectedDigest: String,
                deadline: ContinuousClock.Instant, executable: Bool) throws {
        guard expectedBytes == nil || expectedBytes == byteCount,
              !executable || (bindings.last!.metadata.st_mode & 0o111 != 0
                  && bindings.last!.metadata.st_mode & 0o6000 == 0) else {
            throw LocalTestClientProviderError.changedAsset("A provider asset has a different size or mode.")
        }
        guard try sha256(deadline: deadline) == expectedDigest else {
            throw LocalTestClientProviderError.changedAsset("A local-test provider asset changed from its reviewed SHA-256.")
        }
        try verifyBinding()
    }
    func requireExecutableMode() throws {
        guard let metadata = bindings.last?.metadata, metadata.st_mode & 0o111 != 0,
              metadata.st_mode & 0o6000 == 0 else {
            throw LocalTestClientProviderError.invalidManifest("The local-test executable must be runnable without set-user or set-group privileges.")
        }
        try verifyBinding()
    }
    func sha256(deadline: ContinuousClock.Instant) throws -> String {
        var hasher = SHA256()
        var offset: Int64 = 0
        while offset < byteCount {
            try Task.checkCancellation()
            guard ContinuousClock().now < deadline else { throw LocalTestClientProviderError.unavailable("Provider verification exceeded 30 seconds.") }
            let chunk = try read(offset: offset, count: Int(min(1_024 * 1_024, byteCount - offset)))
            hasher.update(data: chunk)
            offset += Int64(chunk.count)
        }
        try verifyBinding()
        return hasher.finalize().map({ String(format: "%02x", $0) }).joined()
    }
    func verifyBinding() throws {
        for binding in bindings {
            var open = stat()
            var named = stat()
            guard fstat(binding.fd, &open) == 0,
                  fstatat(binding.parent, binding.name, &named, AT_SYMLINK_NOFOLLOW) == 0,
                  Self.sameIdentity(open, binding.metadata), Self.sameIdentity(named, binding.metadata) else {
                throw LocalTestClientProviderError.changedAsset("A provider path was replaced or changed during verification.")
            }
        }
    }
    private static func sameIdentity(_ lhs: stat, _ rhs: stat) -> Bool {
        lhs.st_dev == rhs.st_dev && lhs.st_ino == rhs.st_ino && lhs.st_mode == rhs.st_mode
            && lhs.st_uid == rhs.st_uid && lhs.st_gid == rhs.st_gid && lhs.st_size == rhs.st_size
            && lhs.st_mtimespec.tv_sec == rhs.st_mtimespec.tv_sec && lhs.st_mtimespec.tv_nsec == rhs.st_mtimespec.tv_nsec
            && lhs.st_ctimespec.tv_sec == rhs.st_ctimespec.tv_sec && lhs.st_ctimespec.tv_nsec == rhs.st_ctimespec.tv_nsec
    }
    private static func failure(_ url: URL) -> LocalTestClientProviderError {
        .unavailable("A reviewed provider asset is missing or not a regular, securely bound file: \(url.lastPathComponent).")
    }
}

/// Bounded thin/fat Mach-O load-command inspection; no executable is run to discover dependencies.
struct LocalTestClientMachO {
    var architectures: Set<String> = []
    var libraries: Set<String> = []
    var runPaths: Set<String> = []

    static func read(file: LocalTestClientPinnedFile) throws -> Self {
        let header = try file.read(offset: 0, count: min(32, Int(file.byteCount)))
        guard header.count >= 8 else { throw invalid() }
        let magic = uint32(header, 0, big: true)
        var offsets: [Int64] = []
        if magic == 0xcafebabe || magic == 0xcafebabf {
            let count = Int(uint32(header, 4, big: true))
            guard (1...16).contains(count) else { throw invalid() }
            let width = magic == 0xcafebabe ? 20 : 32
            let table = try file.read(offset: 8, count: count * width)
            for index in 0..<count {
                let base = index * width
                let offset = width == 20 ? UInt64(uint32(table, base + 8, big: true)) : uint64(table, base + 8)
                guard offset <= UInt64(Int64.max), offset < UInt64(file.byteCount) else { throw invalid() }
                offsets.append(Int64(offset))
            }
        } else { offsets = [0] }
        var result = Self()
        for offset in offsets {
            let header = try file.read(offset: offset, count: 32)
            guard uint32(header, 0, big: false) == 0xfeedfacf else { throw invalid() }
            let cpu = uint32(header, 4, big: false)
            if cpu == 0x0100000c { result.architectures.insert("arm64") }
            else if cpu == 0x01000007 { result.architectures.insert("x86_64") }
            else { throw invalid() }
            let commands = Int(uint32(header, 16, big: false))
            let commandBytes = Int(uint32(header, 20, big: false))
            guard commands <= 4096, commandBytes <= 1_024 * 1_024 else { throw invalid() }
            let data = try file.read(offset: offset + 32, count: commandBytes)
            var position = 0
            for _ in 0..<commands {
                guard position + 8 <= data.count else { throw invalid() }
                let command = uint32(data, position, big: false)
                let size = Int(uint32(data, position + 4, big: false))
                guard size >= 8, size <= data.count - position else { throw invalid() }
                let kind = command & 0x7fffffff
                if [UInt32(0x0c), 0x18, 0x1f, 0x23, 0x20].contains(kind) || kind == 0x1c {
                    guard size >= (kind == 0x1c ? 12 : 24) else { throw invalid() }
                    let stringOffset = Int(uint32(data, position + 8, big: false))
                    guard stringOffset >= 12, stringOffset < size else { throw invalid() }
                    let bytes = data[(position + stringOffset)..<(position + size)]
                    guard let zero = bytes.firstIndex(of: 0),
                          let value = String(data: bytes[..<zero], encoding: .utf8),
                          !value.isEmpty, value.utf8.count <= 4096,
                          !value.contains("\n"), !value.contains("\r") else { throw invalid() }
                    if kind == 0x1c { result.runPaths.insert(value) }
                    else { result.libraries.insert(value) }
                }
                position += size
            }
            guard position == data.count else { throw invalid() }
        }
        return result
    }
    private static func uint32(_ data: Data, _ offset: Int, big: Bool) -> UInt32 {
        let bytes = Array(data[offset..<(offset + 4)])
        let ordered = big ? bytes : Array(bytes.reversed())
        return ordered.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    }
    private static func uint64(_ data: Data, _ offset: Int) -> UInt64 {
        data[offset..<(offset + 8)].reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
    }
    private static func invalid() -> LocalTestClientProviderError { .invalidManifest("A provider runtime has unsupported or malformed Mach-O dependency metadata.") }
}
