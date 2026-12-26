import Darwin
import Foundation
import PXECore
import Security
import Synchronization

/// Verified resources for the optional local classifier. Model URLs are never
/// sent over the runner protocol; the owned runner resolves its own bundle.
public struct LocalGGUFModelPayload: Sendable, Equatable {
    public let runnerURL: URL
    public let modelURL: URL
    public let providerIdentitySHA256: String
}

/// Resolves only the fixed resources of the current application. Construction
/// and cached identity reads perform no filesystem or model work. Each explicit
/// admission verifies fresh bytes; a successful identity is informational, not
/// an authority to skip later verification or launch/load checks.
public struct LocalGGUFModelLocator: Sendable {
    static let modelDirectoryPath = "Contents/Resources/ThirdParty/local-model"
    static let manifestFilename = "model-manifest.json"
    static let runnerDirectoryPath = "Contents/Library/LaunchServices"
    static let runnerSigningIdentifier = LocalModelRunnerContract.runnerSigningIdentifier
    static let maximumManifestBytes = 16 * 1_024

    private let applicationBundleURL: URL
    private let expectedModelSHA256: String
    private let expectedModelByteCount: Int64
    private let codeVerifier: @Sendable (URL, URL) throws -> Void
    private let modelChunkObserver: ReadOnlyISODescriptorVerifier.ChunkObserver?
    private final class IdentityState: Sendable {
        let value = Mutex<String?>(nil)
    }
    private let identityState: IdentityState

    public init() {
        applicationBundleURL = Bundle.main.bundleURL
        expectedModelSHA256 = LocalModelRunnerContract.modelSHA256
        expectedModelByteCount = Int64(LocalModelRunnerContract.modelByteCount)
        codeVerifier = Self.verifyOwnedCode
        modelChunkObserver = nil
        identityState = IdentityState()
    }

    /// Internal fixture seam. Production never accepts an external model root,
    /// replacement pins, environment overrides or a disabled signature check.
    init(
        testOnlyApplicationBundleURL: URL,
        modelSHA256: String,
        modelByteCount: Int64,
        codeVerifier: @escaping @Sendable (URL, URL) throws -> Void,
        modelChunkObserver: ReadOnlyISODescriptorVerifier.ChunkObserver? = nil
    ) {
        applicationBundleURL = testOnlyApplicationBundleURL
        expectedModelSHA256 = modelSHA256
        expectedModelByteCount = modelByteCount
        self.codeVerifier = codeVerifier
        self.modelChunkObserver = modelChunkObserver
        identityState = IdentityState()
    }

    public var cachedModelIdentity: String? {
        identityState.value.withLock { $0 }
    }

    /// Called only by an operator-requested readiness/inference admission.
    /// Hashing uses the existing cancellation-aware descriptor verifier.
    @concurrent
    public func locateForInference() async throws -> LocalGGUFModelPayload? {
        do {
            try Task.checkCancellation()
            let payload = try await locateUncached()
            try Task.checkCancellation()
            identityState.value.withLock { $0 = payload?.providerIdentitySHA256 }
            return payload
        } catch {
            identityState.value.withLock { $0 = nil }
            if error is CancellationError { throw error }
            if let error = error as? GemmaClassificationError { throw error }
            throw GemmaClassificationError.integrityFailed(
                "The bundled local model or its owned runner could not be verified."
            )
        }
    }

    private func locateUncached() async throws -> LocalGGUFModelPayload? {
        guard applicationBundleURL.isFileURL,
              applicationBundleURL.pathExtension == "app" else { return nil }
        let access = try LocalModelBundleAccess(applicationBundleURL: applicationBundleURL)
        let resources = try access.openDirectory("Contents/Resources/ThirdParty")
        guard let modelDirectory = try access.openOptionalDirectory(
            "local-model", parent: resources
        ) else { return nil }
        let manifestDescriptor = try access.openRegularFile(
            Self.manifestFilename, parent: modelDirectory,
            minimumBytes: 1, maximumBytes: Int64(Self.maximumManifestBytes)
        )
        let manifestBefore = try ReadOnlyISODescriptorVerifier.seal(
            descriptor: manifestDescriptor,
            failureMessage: "The local model manifest is not a regular file."
        )
        let manifestData = try access.readBounded(
            descriptor: manifestDescriptor, byteCount: Int(manifestBefore.byteCount)
        )
        let manifest = try JSONDecoder().decode(LocalGGUFModelManifest.self, from: manifestData)
        try manifest.validate(
            modelSHA256: expectedModelSHA256, modelByteCount: expectedModelByteCount
        )
        let modelDescriptor = try access.openRegularFile(
            LocalModelRunnerContract.modelFilename, parent: modelDirectory,
            minimumBytes: expectedModelByteCount, maximumBytes: expectedModelByteCount
        )
        let runnerDirectory = try access.openDirectory(Self.runnerDirectoryPath)
        let runnerDescriptor = try access.openRegularFile(
            LocalModelRunnerContract.runnerFilename, parent: runnerDirectory,
            minimumBytes: 1, maximumBytes: 128 * 1_024 * 1_024, executable: true
        )
        let runnerBefore = try ReadOnlyISODescriptorVerifier.seal(
            descriptor: runnerDescriptor,
            failureMessage: "The local model runner is not a regular executable."
        )
        let verification = try await ReadOnlyISODescriptorVerifier.verify(
            descriptor: modelDescriptor,
            expectedByteCount: expectedModelByteCount,
            expectedSHA256: expectedModelSHA256,
            label: "bundled local model",
            expectationName: "pinned local model",
            chunkObserver: modelChunkObserver
        )
        try Task.checkCancellation()
        try access.validateBindings()
        let runnerURL = applicationBundleURL
            .appendingPathComponent(Self.runnerDirectoryPath)
            .appendingPathComponent(LocalModelRunnerContract.runnerFilename)
        let modelURL = applicationBundleURL
            .appendingPathComponent(Self.modelDirectoryPath)
            .appendingPathComponent(LocalModelRunnerContract.modelFilename)
        try codeVerifier(applicationBundleURL, runnerURL)
        try Task.checkCancellation()
        guard try ReadOnlyISODescriptorVerifier.seal(
            descriptor: modelDescriptor, failureMessage: "The local model disappeared."
        ) == verification.seal,
              try ReadOnlyISODescriptorVerifier.seal(
                descriptor: manifestDescriptor, failureMessage: "The local model manifest disappeared."
              ) == manifestBefore,
              try ReadOnlyISODescriptorVerifier.seal(
                descriptor: runnerDescriptor, failureMessage: "The local model runner disappeared."
              ) == runnerBefore else {
            throw GemmaClassificationError.integrityFailed(
                "The local model resources changed during verification."
            )
        }
        try access.validateBindings()
        return LocalGGUFModelPayload(
            runnerURL: runnerURL, modelURL: modelURL,
            providerIdentitySHA256: manifest.providerIdentitySHA256
        )
    }

    private static func verifyOwnedCode(applicationURL: URL, runnerURL: URL) throws {
        let current = try XPCStaticCodeInspector.currentIdentity()
        let application = try XPCStaticCodeInspector.identity(at: applicationURL)
        guard current.identifier == XPCPeerIdentityContract.applicationIdentifier,
              application == current,
              !current.isLinkerSigned else {
            throw GemmaClassificationError.integrityFailed(
                "The local model resources do not belong to the running IPXease application."
            )
        }
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(applicationURL as CFURL, [], &staticCode) == errSecSuccess,
              let staticCode,
              SecStaticCodeCheckValidity(
                staticCode,
                SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode),
                nil
              ) == errSecSuccess else {
            throw GemmaClassificationError.integrityFailed(
                "The application resource seal or nested local model runtime is invalid."
            )
        }
        let runner = try XPCStaticCodeInspector.identity(at: runnerURL)
        guard runner.identifier == Self.runnerSigningIdentifier, !runner.isLinkerSigned else {
            throw GemmaClassificationError.integrityFailed("The bundled local model runner has an unexpected identity.")
        }
        if let team = current.teamIdentifier, !team.isEmpty {
            guard !current.isAdHoc, !runner.isAdHoc, runner.teamIdentifier == team else {
                throw GemmaClassificationError.integrityFailed("The local model runner is not signed by the application team.")
            }
            let requirementText = try XPCPeerIdentityContract.developerRequirement(
                peerIdentifier: Self.runnerSigningIdentifier, teamIdentifier: team
            )
            var requirement: SecRequirement?
            var runnerCode: SecStaticCode?
            guard SecRequirementCreateWithString(requirementText as CFString, [], &requirement) == errSecSuccess,
                  let requirement,
                  SecStaticCodeCreateWithPath(runnerURL as CFURL, [], &runnerCode) == errSecSuccess,
                  let runnerCode,
                  SecStaticCodeCheckValidity(
                    runnerCode, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate), requirement
                  ) == errSecSuccess else {
                throw GemmaClassificationError.integrityFailed("The local model runner's signing requirement failed.")
            }
        } else {
            guard current.isAdHoc, runner.isAdHoc, runner.teamIdentifier == nil else {
                throw GemmaClassificationError.integrityFailed("The local model runner does not match the application's local signing lane.")
            }
        }
    }
}

struct LocalGGUFModelManifest: Codable, Sendable, Equatable {
    struct Model: Codable, Sendable, Equatable {
        var source: String
        var revision: String
        var path: String
        var byteCount: Int64
        var sha256: String
    }
    struct Runtime: Codable, Sendable, Equatable {
        var version: String
        var sourceURL: String
        var sourceRevision: String
        var archiveURL: String
        var archiveByteCount: Int64
        var archiveSHA256: String
        /// Provenance of the unsigned upstream binary. Packaged, re-signed
        /// framework bytes are authenticated by the application code seal.
        var universalBinarySHA256: String
        var xcframeworkTreeHashVersion: Int
        var xcframeworkTreeSHA256: String
        var runnerFilename: String
        var runnerSigningIdentifier: String
    }
    var schemaVersion: Int
    var providerIdentitySHA256: String
    var protocolVersion: Int
    var promptVersion: Int
    var framingVersion: Int
    var policyVersion: Int
    var groundingPolicyVersion: Int
    var classificationInstructionSHA256: String
    var framingSHA256: String
    var outputGrammarSHA256: String
    var samplingPolicySHA256: String
    var groundingPolicySHA256: String
    var model: Model
    var runtime: Runtime

    static var current: Self {
        Self(
            schemaVersion: 1,
            providerIdentitySHA256: LocalModelRunnerContract.providerIdentitySHA256,
            protocolVersion: LocalModelRunnerContract.protocolVersion,
            promptVersion: LocalModelRunnerContract.promptVersion,
            framingVersion: LocalModelRunnerContract.framingVersion,
            policyVersion: LocalModelRunnerContract.policyVersion,
            groundingPolicyVersion: LocalModelRunnerContract.groundingPolicyVersion,
            classificationInstructionSHA256: LocalModelRunnerContract.classificationInstructionSHA256,
            framingSHA256: LocalModelRunnerContract.framingSHA256,
            outputGrammarSHA256: LocalModelRunnerContract.outputGrammarSHA256,
            samplingPolicySHA256: LocalModelRunnerContract.samplingPolicySHA256,
            groundingPolicySHA256: LocalModelRunnerContract.groundingPolicySHA256,
            model: Model(
                source: LocalModelRunnerContract.source,
                revision: LocalModelRunnerContract.modelRevision,
                path: LocalModelRunnerContract.modelFilename,
                byteCount: Int64(LocalModelRunnerContract.modelByteCount),
                sha256: LocalModelRunnerContract.modelSHA256
            ),
            runtime: Runtime(
                version: LocalModelRunnerContract.runtimeVersion,
                sourceURL: LocalModelRunnerContract.runtimeSourceURL,
                sourceRevision: LocalModelRunnerContract.runtimeSourceRevision,
                archiveURL: LocalModelRunnerContract.runtimeArchiveURL,
                archiveByteCount: LocalModelRunnerContract.runtimeArchiveByteCount,
                archiveSHA256: LocalModelRunnerContract.runtimeArchiveSHA256,
                universalBinarySHA256: LocalModelRunnerContract.upstreamUniversalBinarySHA256,
                xcframeworkTreeHashVersion: 1,
                xcframeworkTreeSHA256: "a9e01f2fa7220d4d30be7651a8cc7fe47ee6b42c93c7c5be758795dd27af30a7",
                runnerFilename: LocalModelRunnerContract.runnerFilename,
                runnerSigningIdentifier: LocalGGUFModelLocator.runnerSigningIdentifier
            )
        )
    }

    func validate(modelSHA256: String, modelByteCount: Int64) throws {
        var expected = Self.current
        expected.model.sha256 = modelSHA256
        expected.model.byteCount = modelByteCount
        guard self == expected else {
            throw GemmaClassificationError.integrityFailed(
                "The local model manifest does not match the supported pinned provider contract."
            )
        }
    }
}

/// Retains each traversed directory and file while hashing is suspended, then
/// rebinds every path component to those descriptors before returning URLs.
private final class LocalModelBundleAccess {
    private struct Binding {
        let descriptor: Int32
        let parent: Int32
        let name: String
        let device: dev_t
        let inode: ino_t
        let type: mode_t
    }
    private var descriptors: [Int32] = []
    private var bindings: [Binding] = []
    private var applicationDescriptor: Int32 = -1

    init(applicationBundleURL: URL) throws {
        guard applicationBundleURL.isFileURL, applicationBundleURL.path.hasPrefix("/") else {
            throw Self.failure()
        }
        let root = Darwin.open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard root >= 0 else { throw Self.failure() }
        descriptors.append(root)
        var parent = root
        for name in applicationBundleURL.pathComponents.dropFirst() {
            parent = try openDirectoryComponent(name, parent: parent)
        }
        applicationDescriptor = parent
    }

    deinit { for descriptor in descriptors.reversed() { close(descriptor) } }

    func openDirectory(_ path: String) throws -> Int32 {
        var parent = applicationDescriptor
        for name in path.split(separator: "/", omittingEmptySubsequences: false) {
            parent = try openDirectoryComponent(String(name), parent: parent)
        }
        return parent
    }

    func openOptionalDirectory(_ name: String, parent: Int32) throws -> Int32? {
        do { return try openDirectoryComponent(name, parent: parent, missingPermitted: true) }
        catch LocalModelPathFailure.missing { return nil }
    }

    private func openDirectoryComponent(
        _ name: String, parent: Int32, missingPermitted: Bool = false
    ) throws -> Int32 {
        try Self.validateComponent(name)
        let descriptor = openat(parent, name, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            if missingPermitted, errno == ENOENT { throw LocalModelPathFailure.missing }
            throw Self.failure()
        }
        do { return try retain(descriptor, parent: parent, name: name, type: S_IFDIR) }
        catch { close(descriptor); throw error }
    }

    func openRegularFile(
        _ name: String, parent: Int32, minimumBytes: Int64, maximumBytes: Int64,
        executable: Bool = false
    ) throws -> Int32 {
        try Self.validateComponent(name)
        let descriptor = openat(parent, name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { throw Self.failure() }
        do {
            var metadata = stat()
            guard fstat(descriptor, &metadata) == 0,
                  metadata.st_mode & S_IFMT == S_IFREG, metadata.st_nlink == 1,
                  metadata.st_size >= minimumBytes, metadata.st_size <= maximumBytes,
                  !executable || metadata.st_mode & 0o111 != 0 else { throw Self.failure() }
            return try retain(descriptor, parent: parent, name: name, type: S_IFREG)
        } catch { close(descriptor); throw error }
    }

    private func retain(_ descriptor: Int32, parent: Int32, name: String, type: mode_t) throws -> Int32 {
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0, metadata.st_mode & S_IFMT == type else { throw Self.failure() }
        bindings.append(Binding(
            descriptor: descriptor, parent: parent, name: name,
            device: metadata.st_dev, inode: metadata.st_ino, type: type
        ))
        descriptors.append(descriptor)
        return descriptor
    }

    func readBounded(descriptor: Int32, byteCount: Int) throws -> Data {
        var bytes = [UInt8](repeating: 0, count: byteCount + 1)
        var offset = 0
        while offset < bytes.count {
            let count = bytes.withUnsafeMutableBytes {
                pread(descriptor, $0.baseAddress!.advanced(by: offset), $0.count - offset, off_t(offset))
            }
            if count < 0, errno == EINTR { continue }
            guard count >= 0 else { throw Self.failure() }
            if count == 0 { break }
            offset += count
        }
        guard offset == byteCount else { throw Self.failure() }
        return Data(bytes.prefix(offset))
    }

    func validateBindings() throws {
        for binding in bindings {
            var pathMetadata = stat()
            var descriptorMetadata = stat()
            guard fstatat(binding.parent, binding.name, &pathMetadata, AT_SYMLINK_NOFOLLOW) == 0,
                  fstat(binding.descriptor, &descriptorMetadata) == 0,
                  pathMetadata.st_mode & S_IFMT == binding.type,
                  pathMetadata.st_dev == binding.device, pathMetadata.st_ino == binding.inode,
                  descriptorMetadata.st_dev == binding.device, descriptorMetadata.st_ino == binding.inode else {
                throw Self.failure()
            }
        }
    }

    private static func validateComponent(_ value: String) throws {
        guard !value.isEmpty, value != ".", value != "..", !value.contains("/"), !value.contains("\0") else {
            throw failure()
        }
    }

    private static func failure() -> GemmaClassificationError {
        .integrityFailed("The bundled local model path is missing, linked, or unsafe.")
    }
}

private enum LocalModelPathFailure: Error { case missing }
