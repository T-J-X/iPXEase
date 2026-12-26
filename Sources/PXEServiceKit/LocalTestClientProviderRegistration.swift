import Darwin
import Foundation
import PXECore
import Security

public struct LocalTestClientProviderFirmwareSelection: Sendable, Equatable {
    public var firmware: FirmwareMode
    public var networkROMURL: URL
    public var biosURL: URL?
    public var uefiCodeURL: URL?
    public var uefiVariablesTemplateURL: URL?
    public var matchingPairIdentity: String?
    public init(firmware: FirmwareMode, networkROMURL: URL, biosURL: URL? = nil,
                uefiCodeURL: URL? = nil, uefiVariablesTemplateURL: URL? = nil,
                matchingPairIdentity: String? = nil) {
        self.firmware = firmware; self.networkROMURL = networkROMURL; self.biosURL = biosURL
        self.uefiCodeURL = uefiCodeURL; self.uefiVariablesTemplateURL = uefiVariablesTemplateURL
        self.matchingPairIdentity = matchingPairIdentity
    }
}

public struct LocalTestClientProviderRegistrationRequest: Sendable, Equatable {
    public var executableURL: URL
    public var firmware: [LocalTestClientProviderFirmwareSelection]
    public init(executableURL: URL, firmware: [LocalTestClientProviderFirmwareSelection]) {
        self.executableURL = executableURL; self.firmware = firmware
    }
}

public struct LocalTestClientProviderReview: Sendable, Equatable {
    public let manifest: LocalTestClientProviderManifest
    public let reviewFingerprintSHA256: String
    public let availableFirmware: Set<FirmwareMode>
    public let observedAt: Date
    public let guardianURL: URL
    public let guardianSHA256: String
    public let guardianCodeDirectoryHashHex: String
    let manifestData: Data
    let registrationID: UUID
}

protocol LocalTestClientProviderVersionInspecting: Sendable {
    func version(executableURL: URL) async throws -> String
}

/// Explicit local setup. Inspection is read-only apart from a short unprivileged
/// `--version` subprocess; confirmation installs only small private pin records.
/// It does not launch a VM, start services, publish profiles, or qualify media.
public actor LocalTestClientProviderRegistration {
    private struct Configuration: Codable {
        var schemaVersion: Int
        var manifestName: String
        var manifestSHA256: String
        var guardianSHA256: String
        var guardianCodeDirectoryHashHex: String
    }
    private let configurationRoot: URL
    private let trustedGuardianURL: URL
    private let versionInspector: any LocalTestClientProviderVersionInspecting
    private var busy = false
    private var currentReview: LocalTestClientProviderReview?

    public init(configurationRoot: URL, trustedGuardianURL: URL) {
        self.configurationRoot = configurationRoot
        self.trustedGuardianURL = trustedGuardianURL
        self.versionInspector = LocalTestClientProviderVersionInspector()
    }

    init(configurationRoot: URL, trustedGuardianURL: URL,
         versionInspector: any LocalTestClientProviderVersionInspecting) {
        self.configurationRoot = configurationRoot; self.trustedGuardianURL = trustedGuardianURL
        self.versionInspector = versionInspector
    }

    public func inspect(request: LocalTestClientProviderRegistrationRequest) async throws -> LocalTestClientProviderReview {
        guard !busy else { throw LocalTestClientProviderError.unavailable("Provider preparation is already in progress.") }
        busy = true
        currentReview = nil
        defer { busy = false }
        guard getuid() != 0, geteuid() != 0,
              request.executableURL.isFileURL,
              request.executableURL.lastPathComponent == "qemu-system-x86_64",
              !request.firmware.isEmpty, request.firmware.count <= 2,
              Set(request.firmware.map(\.firmware)).count == request.firmware.count else {
            throw LocalTestClientProviderError.invalidManifest("Choose the installed QEMU x86-64 executable and one complete firmware set per mode.")
        }
        let deadline = ContinuousClock().now.advanced(by: .seconds(30))
        let executableURL = request.executableURL.resolvingSymlinksInPath().standardizedFileURL
        let executableIdentity = try XPCStaticCodeInspector.identity(at: executableURL)
        let executable = try Self.inspectAsset(executableURL, executable: true, deadline: deadline)
        let executableFile = try LocalTestClientPinnedFile.open(executableURL, maximumBytes: executable.byteCount)
        defer { executableFile.close() }
        let image = try LocalTestClientMachO.read(file: executableFile)
        let host = Self.hostArchitecture
        guard image.architectures.contains(host) else {
            throw LocalTestClientProviderError.invalidManifest("The selected QEMU does not support this Mac's native architecture.")
        }
        // Nothing is executed until strict static-code, descriptor and native Mach-O checks pass.
        let version = try await versionInspector.version(executableURL: executableURL)
        try Task.checkCancellation()
        guard version == "11.1.2" else {
            throw LocalTestClientProviderError.invalidManifest("Local Test Boot currently requires the reviewed QEMU 11.1.2 provider.")
        }
        try executableFile.verify(byteCount: executable.byteCount, digest: executable.sha256, deadline: deadline, executable: true)
        try LocalTestClientProvider.verifyStaticCode(executableURL, expectedCDHash: executableIdentity.cdHash)
        let libraries = try discoverLibraries(executableURL: executableURL, image: image, deadline: deadline)
        let firmware = try request.firmware.map { selection -> LocalTestClientProviderManifest.Firmware in
            let networkROM = try Self.inspectAsset(selection.networkROMURL, deadline: deadline)
            switch selection.firmware {
            case .legacyBIOS:
                guard let biosURL = selection.biosURL, selection.uefiCodeURL == nil,
                      selection.uefiVariablesTemplateURL == nil else { throw LocalTestClientProviderError.invalidArguments }
                return .init(mode: .legacyBIOS, networkROM: networkROM, bios: try Self.inspectAsset(biosURL, deadline: deadline),
                             uefiCode: nil, uefiVariablesTemplate: nil, matchingPairIdentity: nil)
            case .uefiX64:
                guard selection.biosURL == nil, let codeURL = selection.uefiCodeURL,
                      let varsURL = selection.uefiVariablesTemplateURL,
                      let pair = selection.matchingPairIdentity, !pair.isEmpty else {
                    throw LocalTestClientProviderError.invalidManifest("Choose an explicitly matching reviewed UEFI CODE and VARS pair.")
                }
                return .init(mode: .uefiX64, networkROM: networkROM, bios: nil,
                             uefiCode: try Self.inspectAsset(codeURL, deadline: deadline),
                             uefiVariablesTemplate: try Self.inspectAsset(varsURL, deadline: deadline), matchingPairIdentity: pair)
            }
        }
        let guardian = try inspectTrustedGuardian(deadline: deadline)
        let manifest = LocalTestClientProviderManifest(schemaVersion: 1, version: version,
            machine: "pc-q35-11.1", networkDevice: "e1000e", hostArchitecture: host,
            executable: executable, libraries: libraries, firmware: firmware)
        try LocalTestClientProvider.validateManifest(manifest)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(manifest)
        guard bytes.count <= 64 * 1024 else { throw LocalTestClientProviderError.invalidManifest("The provider review exceeds its record budget.") }
        let fingerprint = Self.reviewFingerprint(manifestData: bytes, guardianURL: trustedGuardianURL,
                                                 guardianSHA256: guardian.sha256, guardianCDHash: guardian.codeDirectoryHashHex!)
        let review = LocalTestClientProviderReview(manifest: manifest, reviewFingerprintSHA256: fingerprint,
            availableFirmware: Set(firmware.map(\.mode)), observedAt: Date(), guardianURL: trustedGuardianURL,
            guardianSHA256: guardian.sha256, guardianCodeDirectoryHashHex: guardian.codeDirectoryHashHex!,
            manifestData: bytes, registrationID: UUID())
        currentReview = review
        return review
    }

    public func confirm(review: LocalTestClientProviderReview) async throws -> LocalTestClientProvider {
        guard !busy, let admitted = currentReview, admitted == review,
              review.reviewFingerprintSHA256 == Self.reviewFingerprint(manifestData: review.manifestData,
                guardianURL: review.guardianURL, guardianSHA256: review.guardianSHA256,
                guardianCDHash: review.guardianCodeDirectoryHashHex) else {
            throw LocalTestClientProviderError.invalidManifest("Provider files changed or the review is no longer current. Inspect them again before confirming.")
        }
        busy = true
        defer { busy = false }
        let directory = try LocalTestClientProviderRecordDirectory.open(configurationRoot, create: true)
        defer { directory.close() }
        let manifestName = "provider-\(UUID().uuidString.lowercased()).json"
        let manifestDigest = LocalTestClientProvider.digest(review.manifestData)
        let provider = LocalTestClientProvider(manifestURL: configurationRoot.appendingPathComponent(manifestName),
            expectedManifestSHA256: manifestDigest, trustedGuardianURL: trustedGuardianURL,
            trustedGuardianSHA256: review.guardianSHA256,
            trustedGuardianCodeDirectoryHashHex: review.guardianCodeDirectoryHashHex)
        let previous = try? Self.readConfiguration(directory: directory)
        try directory.writeNew(name: manifestName, data: review.manifestData)
        do {
            // Confirmation checks the exact persisted bytes, every dependency and both selected
            // firmware families again; inspection alone never grants launch capability.
            for firmware in review.availableFirmware { _ = try provider.validate(firmware: firmware) }
            _ = try inspectTrustedGuardian(deadline: ContinuousClock().now.advanced(by: .seconds(30)))
            try Task.checkCancellation()
            let configuration = Configuration(schemaVersion: 1, manifestName: manifestName,
                manifestSHA256: manifestDigest, guardianSHA256: review.guardianSHA256,
                guardianCodeDirectoryHashHex: review.guardianCodeDirectoryHashHex)
            let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
            try directory.replace(name: "approved-provider.json", data: encoder.encode(configuration))
            currentReview = nil
            // Only the previous generated manifest with its recorded digest is disposable.
            if let previous, previous.manifestName != manifestName {
                try? directory.removeVerified(name: previous.manifestName, digest: previous.manifestSHA256)
            }
            return provider
        } catch {
            if error is LocalTestClientProviderRecordCommitError {
                // Rename has committed: preserve the manifest referenced by the new config,
                // even when the subsequent directory fsync cannot establish durability.
                currentReview = nil
            } else {
                try? directory.removeVerified(name: manifestName, digest: manifestDigest)
            }
            throw error
        }
    }

    public func configuredProvider() throws -> LocalTestClientProvider? {
        guard !busy else { throw LocalTestClientProviderError.unavailable("Provider preparation is in progress.") }
        return try Self.readConfiguredProvider(configurationRoot: configurationRoot, trustedGuardianURL: trustedGuardianURL)
    }

    /// Read-only loader for app composition; launch still performs fresh full provider validation.
    public static func readConfiguredProvider(configurationRoot: URL, trustedGuardianURL: URL) throws -> LocalTestClientProvider? {
        guard FileManager.default.fileExists(atPath: configurationRoot.path) else { return nil }
        let directory = try LocalTestClientProviderRecordDirectory.open(configurationRoot, create: false)
        defer { directory.close() }
        guard let configuration = try Self.readConfiguration(directory: directory) else { return nil }
        let guardian = try Self.inspectTrustedGuardian(trustedGuardianURL: trustedGuardianURL,
            deadline: ContinuousClock().now.advanced(by: .seconds(30)))
        guard guardian.sha256 == configuration.guardianSHA256,
              guardian.codeDirectoryHashHex == configuration.guardianCodeDirectoryHashHex else {
            throw LocalTestClientProviderError.changedAsset("The saved provider approval belongs to a different installed supervisor. Review the provider again.")
        }
        return LocalTestClientProvider(manifestURL: configurationRoot.appendingPathComponent(configuration.manifestName),
            expectedManifestSHA256: configuration.manifestSHA256, trustedGuardianURL: trustedGuardianURL,
            trustedGuardianSHA256: configuration.guardianSHA256,
            trustedGuardianCodeDirectoryHashHex: configuration.guardianCodeDirectoryHashHex)
    }

    private static func readConfiguration(directory: LocalTestClientProviderRecordDirectory) throws -> Configuration? {
        guard let data = try directory.readOptional(name: "approved-provider.json") else { return nil }
        let configuration = try JSONDecoder().decode(Configuration.self, from: data)
        guard configuration.schemaVersion == 1, configuration.manifestName.hasPrefix("provider-"),
              configuration.manifestName.hasSuffix(".json"),
              UUID(uuidString: String(configuration.manifestName.dropFirst(9).dropLast(5))) != nil,
              LocalTestClientProvider.isHex(configuration.manifestSHA256, count: 64),
              LocalTestClientProvider.isHex(configuration.guardianSHA256, count: 64),
              LocalTestClientProvider.isCodeHash(configuration.guardianCodeDirectoryHashHex) else {
            throw LocalTestClientProviderError.invalidManifest("The saved local-test provider approval is invalid. Inspect the provider again.")
        }
        return configuration
    }

    private static func inspectAsset(_ supplied: URL, executable: Bool = false,
                              deadline: ContinuousClock.Instant) throws -> LocalTestClientProviderManifest.Asset {
        guard supplied.isFileURL else { throw LocalTestClientProviderError.invalidArguments }
        let url = supplied.resolvingSymlinksInPath().standardizedFileURL
        let file = try LocalTestClientPinnedFile.open(url, maximumBytes: 512 * 1024 * 1024)
        defer { file.close() }
        let digest = try file.sha256(deadline: deadline)
        var libraries: [String] = [], runPaths: [String] = []
        var codeHash: String?
        if executable {
            try file.requireExecutableMode()
            let identity = try XPCStaticCodeInspector.identity(at: url)
            guard !identity.isLinkerSigned else { throw LocalTestClientProviderError.invalidManifest("A linker-only signature cannot identify the selected provider.") }
            codeHash = identity.cdHash
            let image = try LocalTestClientMachO.read(file: file)
            libraries = image.libraries.sorted(); runPaths = image.runPaths.sorted()
        }
        try file.verifyBinding()
        return .init(path: url.path, byteCount: file.byteCount, sha256: digest,
            sourceURL: Self.localProvenanceURL(url),
            license: "Local operator-selected installation; retain upstream notices. Redistribution is not approved by this record.",
            codeDirectoryHashHex: codeHash, linkedLibraries: libraries, runPaths: runPaths)
    }

    private func discoverLibraries(executableURL: URL, image: LocalTestClientMachO,
                                   deadline: ContinuousClock.Instant) throws -> [LocalTestClientProviderManifest.Asset] {
        let executableDirectory = executableURL.deletingLastPathComponent()
        var pending = [(executableURL, image, [String]())]
        var visited: Set<String> = [executableURL.path]
        var assets: [LocalTestClientProviderManifest.Asset] = []
        while let (url, image, inherited) = pending.popLast() {
            try Task.checkCancellation()
            let loader = url.deletingLastPathComponent()
            func expand(_ path: String) -> String? {
                if path.hasPrefix("/") { return path }
                if path.hasPrefix("@loader_path/") { return loader.appendingPathComponent(String(path.dropFirst(13))).standardizedFileURL.path }
                if path.hasPrefix("@executable_path/") { return executableDirectory.appendingPathComponent(String(path.dropFirst(17))).standardizedFileURL.path }
                return nil
            }
            let searchPaths = try image.runPaths.sorted().map { path -> String in
                guard let result = expand(path) else { throw LocalTestClientProviderError.invalidManifest("The selected runtime has an unresolved search path.") }
                return result
            } + inherited
            for reference in image.libraries {
                if (reference.hasPrefix("/usr/lib/") || reference.hasPrefix("/System/Library/")),
                   LocalTestClientProvider.canonicalPath(URL(fileURLWithPath: reference)) { continue }
                let candidates: [String]
                if reference.hasPrefix("@rpath/") {
                    candidates = searchPaths.map { URL(fileURLWithPath: $0).appendingPathComponent(String(reference.dropFirst(7))).path }
                } else if let expanded = expand(reference) { candidates = [expanded] }
                else { throw LocalTestClientProviderError.invalidManifest("The selected QEMU runtime has an unresolved relative dependency.") }
                let resolved = Set(candidates.compactMap { path -> URL? in
                    guard FileManager.default.fileExists(atPath: path) else { return nil }
                    return URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL
                })
                guard resolved.count == 1, let dependency = resolved.first else {
                    throw LocalTestClientProviderError.invalidManifest("A QEMU runtime dependency is missing or ambiguous.")
                }
                guard visited.insert(dependency.path).inserted else { continue }
                guard assets.count < 128 else { throw LocalTestClientProviderError.invalidManifest("The QEMU dependency closure is too large.") }
                let file = try LocalTestClientPinnedFile.open(dependency, maximumBytes: 512 * 1024 * 1024)
                let dependencyImage: LocalTestClientMachO
                do { dependencyImage = try LocalTestClientMachO.read(file: file); file.close() }
                catch { file.close(); throw error }
                guard dependencyImage.architectures.contains(Self.hostArchitecture) else { throw LocalTestClientProviderError.invalidArguments }
                var asset = try Self.inspectAsset(dependency, deadline: deadline)
                asset.linkedLibraries = dependencyImage.libraries.sorted(); asset.runPaths = dependencyImage.runPaths.sorted()
                assets.append(asset)
                pending.append((dependency, dependencyImage, searchPaths))
            }
        }
        return assets.sorted { $0.path < $1.path }
    }

    private func inspectTrustedGuardian(deadline: ContinuousClock.Instant) throws -> LocalTestClientProviderManifest.Asset {
        try Self.inspectTrustedGuardian(trustedGuardianURL: trustedGuardianURL, deadline: deadline)
    }

    private static func inspectTrustedGuardian(trustedGuardianURL: URL, deadline: ContinuousClock.Instant) throws -> LocalTestClientProviderManifest.Asset {
        let expected = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/IPXeaseLocalTestSupervisor").standardizedFileURL
        let app = try XPCStaticCodeInspector.currentIdentity()
        let bundle = try XPCStaticCodeInspector.identity(at: Bundle.main.bundleURL)
        guard expected == trustedGuardianURL.standardizedFileURL,
              app.identifier == XPCPeerIdentityContract.applicationIdentifier, app == bundle else {
            throw LocalTestClientProviderError.unavailable("Install the paired IPXease build containing its trusted Local Test Boot supervisor.")
        }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &code) == errSecSuccess,
              let code, SecStaticCodeCheckValidity(code,
                SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode), nil) == errSecSuccess else {
            throw LocalTestClientProviderError.changedAsset("The application seal does not validate its trusted test-client supervisor.")
        }
        let asset = try Self.inspectAsset(trustedGuardianURL, executable: true, deadline: deadline)
        let guardian = try XPCStaticCodeInspector.identity(at: trustedGuardianURL)
        guard guardian.identifier == "dev.pxestudio.local-test-supervisor", !guardian.isLinkerSigned,
              app.teamIdentifier == guardian.teamIdentifier, app.isAdHoc == guardian.isAdHoc else {
            throw LocalTestClientProviderError.changedAsset("The test-client supervisor does not belong to this application's signing lane.")
        }
        return asset
    }

    static func reviewFingerprint(manifestData: Data, guardianURL: URL,
                                  guardianSHA256: String, guardianCDHash: String) -> String {
        var data = Data("IPXease Local Test Provider Review v1\n".utf8)
        data.append(manifestData)
        data.append(Data("\n\(guardianURL.path)\n\(guardianSHA256)\n\(guardianCDHash)".utf8))
        return LocalTestClientProvider.digest(data)
    }
    private static var hostArchitecture: String {
        #if arch(arm64)
        "arm64"
        #elseif arch(x86_64)
        "x86_64"
        #else
        "unsupported"
        #endif
    }
    private static func localProvenanceURL(_ url: URL) -> String {
        let parts = url.pathComponents
        if let index = parts.firstIndex(of: "Cellar"), index + 1 < parts.count {
            let formula = parts[index + 1]
            if formula.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-+@._".contains($0)) }) {
                return "https://formulae.brew.sh/formula/\(formula)"
            }
        }
        return "https://www.qemu.org/download/"
    }
}

/// A fixed --version command with no shell, sanitized environment and bounded output.
/// This actor alone calls waitpid for its direct posix_spawn child. Until that wait
/// reaps the child, its PID cannot be reused; every signal repeats WNOHANG first.
actor LocalTestClientProviderVersionInspector: LocalTestClientProviderVersionInspecting {
    private struct OwnedChild {
        let pid: pid_t
        let observedBirth: LocalTestClientProcessIdentity?
    }
    private var retainedChild: OwnedChild?
    private var operationActive = false
    private(set) var lastObservedBirth: LocalTestClientProcessIdentity?
    private let requestTimeout: Duration
    private let stopGrace: Duration

    init(requestTimeout: Duration = .seconds(3), stopGrace: Duration = .seconds(3)) {
        self.requestTimeout = max(.milliseconds(10), min(requestTimeout, .seconds(3)))
        self.stopGrace = max(.milliseconds(10), min(stopGrace, .seconds(3)))
    }
    var retainedPIDForTesting: Int32? { retainedChild?.pid }
    func stopOwnedChild() async throws {
        if let retainedChild { try await stopRetained(retainedChild) }
    }

    func version(executableURL: URL) async throws -> String {
        try Task.checkCancellation()
        guard !operationActive else { throw LocalTestClientProviderError.unavailable("Provider inspection is already in progress.") }
        operationActive = true
        defer { operationActive = false }
        if let retainedChild, case .exited = try poll(retainedChild) { self.retainedChild = nil }
        guard retainedChild == nil, getuid() != 0, geteuid() != 0 else {
            throw LocalTestClientProviderError.unavailable("The provider inspection child has not finished cleanup.")
        }
        let spawned = try Self.spawn(executableURL: executableURL)
        let descriptor = spawned.descriptor
        defer { Darwin.close(descriptor) }
        let birth = try? LocalTestProcessObservation.identity(pid: spawned.pid)
        let child = OwnedChild(pid: spawned.pid, observedBirth: birth)
        retainedChild = child
        lastObservedBirth = birth
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: requestTimeout)
        var output = Data()
        var exitStatus: Int32?
        do {
            while true {
                try Task.checkCancellation()
                guard clock.now < deadline else { throw LocalTestClientProviderError.unavailable("QEMU version inspection exceeded its bounded deadline.") }
                var bytes = [UInt8](repeating: 0, count: 4096)
                let count = bytes.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
                if count > 0 {
                    output.append(contentsOf: bytes.prefix(count))
                    guard output.count <= 32 * 1024 else { throw LocalTestClientProviderError.invalidManifest("The selected QEMU exceeded its version-output budget.") }
                } else if count < 0, errno != EAGAIN, errno != EWOULDBLOCK, errno != EINTR {
                    throw LocalTestClientProviderError.unavailable("The QEMU version output could not be read.")
                }
                if exitStatus == nil, case .exited(let status) = try poll(child) {
                    exitStatus = status
                    retainedChild = nil
                }
                if let exitStatus, count <= 0 {
                    guard exitStatus == 0 else { throw LocalTestClientProviderError.invalidManifest("The selected QEMU rejected version inspection.") }
                    break
                }
                try await Task.sleep(for: .milliseconds(10))
            }
            let text = String(decoding: output, as: UTF8.self)
            guard let first = text.split(whereSeparator: \.isNewline).first,
                  first.hasPrefix("QEMU emulator version ") else { throw LocalTestClientProviderError.invalidManifest("The selected executable did not identify itself as QEMU.") }
            return String(first.dropFirst("QEMU emulator version ".count).split(separator: " ").first ?? "")
        } catch {
            if retainedChild != nil { try await stopRetained(child) }
            throw error
        }
    }

    private enum ChildState { case running, exited(Int32) }
    private func poll(_ child: OwnedChild) throws -> ChildState {
        guard retainedChild?.pid == child.pid else { return .exited(0) }
        var status: Int32 = 0
        var result: pid_t
        repeat { result = Darwin.waitpid(child.pid, &status, WNOHANG) } while result < 0 && errno == EINTR
        if result == 0 { return .running }
        if result == child.pid { return .exited(status) }
        // ECHILD gives no remaining direct-child authority. Never signal a PID
        // after another reaper/SIGCHLD policy consumed that relationship.
        if result < 0, errno == ECHILD { return .exited(-1) }
        throw LocalTestClientProviderError.unavailable("The provider inspection child's wait ownership could not be established.")
    }

    private func stopRetained(_ child: OwnedChild) async throws {
        let clock = ContinuousClock()
        for (signal, duration) in [(SIGTERM, stopGrace), (SIGINT, Duration.seconds(1)), (SIGKILL, .seconds(2))] {
            guard retainedChild?.pid == child.pid else { return }
            if case .exited = try poll(child) { retainedChild = nil; return }
            if let birth = child.observedBirth,
               let current = try? LocalTestProcessObservation.identity(pid: child.pid) {
                guard birth.hasSameBirth(as: current), birth.effectiveUserIdentifier == current.effectiveUserIdentifier,
                      birth.parentProcessIdentifier == current.parentProcessIdentifier,
                      birth.executablePath == current.executablePath else {
                    throw LocalTestClientProviderError.unavailable("The inspection child's kernel identity changed; signal authority is retained for review.")
                }
            }
            // WNOHANG == 0 just proved the PID belongs to our unreaped direct
            // child. Exit during this gap leaves a zombie until our own next wait,
            // so the PID remains unreusable even if proc_pidpath is unavailable.
            guard Darwin.kill(child.pid, signal) == 0 || errno == ESRCH else {
                throw LocalTestClientProviderError.unavailable("The owned provider inspection child could not be stopped; preparation remains unavailable.")
            }
            let deadline = clock.now.advanced(by: duration)
            while clock.now < deadline {
                if case .exited = try poll(child) { retainedChild = nil; return }
                try? await Task.sleep(for: .milliseconds(10))
                await Task.yield()
            }
        }
        if case .exited = try poll(child) { retainedChild = nil; return }
        throw LocalTestClientProviderError.unavailable("The provider inspection child did not exit; its wait ownership is retained.")
    }

    private static func spawn(executableURL: URL) throws -> (pid: pid_t, descriptor: Int32) {
        guard LocalTestClientProvider.canonicalPath(executableURL) else { throw LocalTestClientProviderError.invalidArguments }
        let executable = try LocalTestClientPinnedFile.open(executableURL, maximumBytes: 512 * 1024 * 1024)
        defer { executable.close() }
        try executable.requireExecutableMode()
        var descriptors: [Int32] = [-1, -1]
        guard Darwin.pipe(&descriptors) == 0 else { throw unavailable() }
        var keepRead = false
        defer {
            if !keepRead { Darwin.close(descriptors[0]) }
            Darwin.close(descriptors[1])
        }
        // GUI launches need not have descriptors 0/1/2 open. Keep pipe endpoints
        // above stdio so later dup2/close file actions cannot close a new stdio fd.
        for index in 0..<2 {
            let original = descriptors[index]
            let secured = fcntl(original, F_DUPFD_CLOEXEC, 3)
            guard secured >= 0 else { throw unavailable() }
            Darwin.close(original)
            descriptors[index] = secured
        }
        guard fcntl(descriptors[0], F_SETFD, FD_CLOEXEC) == 0,
              fcntl(descriptors[1], F_SETFD, FD_CLOEXEC) == 0,
              fcntl(descriptors[0], F_SETFL, O_NONBLOCK) == 0 else { throw unavailable() }
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        guard posix_spawn_file_actions_init(&actions) == 0 else { throw unavailable() }
        defer { posix_spawn_file_actions_destroy(&actions) }
        guard posix_spawnattr_init(&attributes) == 0 else { throw unavailable() }
        defer { posix_spawnattr_destroy(&attributes) }
        guard posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT)) == 0,
              posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0) == 0,
              posix_spawn_file_actions_adddup2(&actions, descriptors[1], STDOUT_FILENO) == 0,
              posix_spawn_file_actions_adddup2(&actions, descriptors[1], STDERR_FILENO) == 0,
              posix_spawn_file_actions_addclose(&actions, descriptors[0]) == 0,
              posix_spawn_file_actions_addclose(&actions, descriptors[1]) == 0 else { throw unavailable() }
        let argumentStrings = [executableURL.path, "--version"]
        let environmentStrings = ["LANG=C", "LC_ALL=C", "PATH=/usr/bin:/bin"]
        var arguments = argumentStrings.map { strdup($0) } + [nil]
        var environment = environmentStrings.map { strdup($0) } + [nil]
        defer {
            for value in arguments { if let value { free(value) } }
            for value in environment { if let value { free(value) } }
        }
        guard arguments.dropLast().allSatisfy({ $0 != nil }), environment.dropLast().allSatisfy({ $0 != nil }) else { throw unavailable() }
        var pid: pid_t = 0
        try executable.verifyBinding()
        let result = arguments.withUnsafeMutableBufferPointer { argumentBuffer in
            environment.withUnsafeMutableBufferPointer { environmentBuffer in
                posix_spawn(&pid, executableURL.path, &actions, &attributes, argumentBuffer.baseAddress!, environmentBuffer.baseAddress!)
            }
        }
        guard result == 0, pid > 1 else { throw unavailable() }
        keepRead = true
        return (pid, descriptors[0])
    }
    private static func unavailable() -> LocalTestClientProviderError {
        .unavailable("The unprivileged bounded provider inspection child could not be started.")
    }
}

enum LocalTestClientProviderRecordCommitError: Error {
    case durabilityUncertain
}

final class LocalTestClientProviderRecordDirectory {
    private var descriptor: Int32
    private let rootURL: URL
    private let device: dev_t
    private let inode: ino_t
    private init(descriptor: Int32, rootURL: URL, metadata: stat) {
        self.descriptor = descriptor; self.rootURL = rootURL; device = metadata.st_dev; inode = metadata.st_ino
    }
    deinit { close() }
    func close() { if descriptor >= 0 { Darwin.close(descriptor); descriptor = -1 } }
    static func open(_ root: URL, create: Bool) throws -> LocalTestClientProviderRecordDirectory {
        let home = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath().standardizedFileURL.path
        guard LocalTestClientProvider.canonicalPath(root), root.path.hasPrefix(home + "/") else {
            throw LocalTestClientProviderError.invalidManifest("Provider approval records must be stored below the operator's home.")
        }
        var parent = Darwin.open("/", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard parent >= 0 else { throw failure() }
        defer { if parent >= 0 { Darwin.close(parent) } }
        let components = root.pathComponents.dropFirst()
        for (index, name) in components.enumerated() {
            let last = index == components.count - 1
            var fd = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            if fd < 0, errno == ENOENT, create {
                guard mkdirat(parent, name, 0o700) == 0 else { throw failure() }
                fd = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            }
            guard fd >= 0 else { throw failure() }
            Darwin.close(parent); parent = fd
            if last {
                var metadata = stat()
                guard fstat(fd, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFDIR,
                      metadata.st_uid == getuid(), metadata.st_mode & 0o777 == 0o700 else { throw failure() }
                parent = -1
                return .init(descriptor: fd, rootURL: root, metadata: metadata)
            }
        }
        throw failure()
    }
    private func verifyDirectory() throws {
        var open = stat(), named = stat()
        guard descriptor >= 0, fstat(descriptor, &open) == 0, lstat(rootURL.path, &named) == 0,
              open.st_dev == device, open.st_ino == inode, named.st_dev == device, named.st_ino == inode,
              open.st_uid == getuid(), open.st_mode & 0o777 == 0o700, named.st_mode & S_IFMT == S_IFDIR else { throw Self.failure() }
    }
    func readOptional(name: String) throws -> Data? {
        try verifyDirectory()
        guard Self.validName(name) else { throw Self.failure() }
        let fd = openat(descriptor, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        if fd < 0, errno == ENOENT { return nil }
        guard fd >= 0 else { throw Self.failure() }
        defer { Darwin.close(fd) }
        var metadata = stat()
        guard fstat(fd, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == getuid(), metadata.st_nlink == 1,
              metadata.st_mode & 0o777 == 0o600, (1...65536).contains(metadata.st_size) else { throw Self.failure() }
        var bytes = [UInt8](repeating: 0, count: Int(metadata.st_size))
        var total = 0
        while total < bytes.count {
            let count = bytes.withUnsafeMutableBytes { pread(fd, $0.baseAddress!.advanced(by: total), $0.count - total, off_t(total)) }
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { throw Self.failure() }; total += count
        }
        var after = stat(), named = stat()
        guard fstat(fd, &after) == 0, fstatat(descriptor, name, &named, AT_SYMLINK_NOFOLLOW) == 0,
              Self.sameRecord(after, metadata), Self.sameRecord(named, metadata) else { throw Self.failure() }
        return Data(bytes)
    }
    func writeNew(name: String, data: Data) throws {
        try verifyDirectory()
        guard Self.validName(name), (1...65536).contains(data.count) else { throw Self.failure() }
        let fd = openat(descriptor, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw Self.failure() }
        defer { Darwin.close(fd) }
        do {
            var total = 0
            while total < data.count {
                let count = data.withUnsafeBytes { Darwin.write(fd, $0.baseAddress!.advanced(by: total), data.count - total) }
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { throw Self.failure() }; total += count
            }
            guard fsync(fd) == 0 else { throw Self.failure() }
        } catch { _ = unlinkat(descriptor, name, 0); throw error }
    }
    func replace(name: String, data: Data) throws {
        let temporary = "approval-\(UUID().uuidString.lowercased()).tmp"
        try writeNew(name: temporary, data: data)
        do {
            try verifyDirectory()
            guard Self.validName(name), renameat(descriptor, temporary, descriptor, name) == 0 else { throw Self.failure() }
            guard fsync(descriptor) == 0 else { throw LocalTestClientProviderRecordCommitError.durabilityUncertain }
        } catch { _ = unlinkat(descriptor, temporary, 0); throw error }
    }
    func removeVerified(name: String, digest: String) throws {
        guard name.hasPrefix("provider-"), name.hasSuffix(".json"),
              let data = try readOptional(name: name), LocalTestClientProvider.digest(data) == digest else { throw Self.failure() }
        try verifyDirectory()
        guard unlinkat(descriptor, name, 0) == 0, fsync(descriptor) == 0 else { throw Self.failure() }
    }
    private static func validName(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 128 && name != "." && name != ".." && !name.contains("/") && !name.utf8.contains(0)
    }
    private static func sameRecord(_ lhs: stat, _ rhs: stat) -> Bool {
        lhs.st_dev == rhs.st_dev && lhs.st_ino == rhs.st_ino && lhs.st_mode == rhs.st_mode
            && lhs.st_uid == rhs.st_uid && lhs.st_gid == rhs.st_gid && lhs.st_nlink == rhs.st_nlink
            && lhs.st_size == rhs.st_size
            && lhs.st_mtimespec.tv_sec == rhs.st_mtimespec.tv_sec && lhs.st_mtimespec.tv_nsec == rhs.st_mtimespec.tv_nsec
            && lhs.st_ctimespec.tv_sec == rhs.st_ctimespec.tv_sec && lhs.st_ctimespec.tv_nsec == rhs.st_ctimespec.tv_nsec
    }
    private static func failure() -> LocalTestClientProviderError { .invalidManifest("The private provider approval record could not be safely read or updated.") }
}
