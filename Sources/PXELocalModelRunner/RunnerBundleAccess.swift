import CryptoKit
import Darwin
import Foundation
import MachO
import PXECore
import Security

/// Retains every non-symlink directory and file descriptor from / to the fixed
/// bundle resource. No request, environment or argv value supplies a path.
final class LocalRunnerBundleAccess {
    struct Seal: Equatable {
        let device: dev_t
        let inode: ino_t
        let bytes: off_t
        let modifiedSeconds: Int
        let modifiedNanoseconds: Int
        let changedSeconds: Int
        let changedNanoseconds: Int

        init(_ descriptor: Int32) throws {
            var metadata = stat()
            guard fstat(descriptor, &metadata) == 0,
                  metadata.st_mode & S_IFMT == S_IFREG, metadata.st_nlink == 1 else {
                throw LocalRunnerFailure.unavailable
            }
            device = metadata.st_dev; inode = metadata.st_ino; bytes = metadata.st_size
            modifiedSeconds = metadata.st_mtimespec.tv_sec
            modifiedNanoseconds = metadata.st_mtimespec.tv_nsec
            changedSeconds = metadata.st_ctimespec.tv_sec
            changedNanoseconds = metadata.st_ctimespec.tv_nsec
        }
    }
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
    let applicationURL: URL
    let executableURL: URL
    private var applicationDescriptor: Int32 = -1

    init() throws {
        var size: UInt32 = 0
        _ = _NSGetExecutablePath(nil, &size)
        guard size > 0, size <= 16_384 else { throw LocalRunnerFailure.incompatible }
        var bytes = [CChar](repeating: 0, count: Int(size))
        guard _NSGetExecutablePath(&bytes, &size) == 0,
              let terminator = bytes.firstIndex(of: 0), terminator > 0,
              let executablePath = String(bytes: bytes[..<terminator].map { UInt8(bitPattern: $0) }, encoding: .utf8) else {
            throw LocalRunnerFailure.incompatible
        }
        let executable = URL(fileURLWithPath: executablePath).standardizedFileURL
        let components = executable.pathComponents
        guard Array(components.suffix(4)) == ["Contents", "Library", "LaunchServices", LocalModelRunnerContract.runnerFilename] else {
            throw LocalRunnerFailure.incompatible
        }
        executableURL = executable
        applicationURL = executable.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        guard applicationURL.pathExtension == "app" else { throw LocalRunnerFailure.incompatible }
        let root = Darwin.open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard root >= 0 else { throw LocalRunnerFailure.unavailable }
        descriptors.append(root)
        do {
            var parent = root
            for name in applicationURL.pathComponents.dropFirst() {
                parent = try openDirectoryComponent(name, parent: parent)
            }
            applicationDescriptor = parent
        } catch {
            for descriptor in descriptors.reversed() { close(descriptor) }
            descriptors.removeAll()
            throw error
        }
    }

    deinit { for descriptor in descriptors.reversed() { close(descriptor) } }

    func openModel() throws -> Int32 {
        var parent = applicationDescriptor
        for name in ["Contents", "Resources", "ThirdParty", "local-model"] {
            parent = try openDirectoryComponent(name, parent: parent)
        }
        let name = LocalModelRunnerContract.modelFilename
        try Self.validateComponent(name)
        let descriptor = openat(parent, name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { throw LocalRunnerFailure.unavailable }
        do {
            let seal = try Seal(descriptor)
            guard seal.bytes == LocalModelRunnerContract.modelByteCount else { throw LocalRunnerFailure.incompatible }
            return try retain(descriptor, parent: parent, name: name, type: S_IFREG)
        } catch { close(descriptor); throw error }
    }

    private func openDirectoryComponent(_ name: String, parent: Int32) throws -> Int32 {
        try Self.validateComponent(name)
        let descriptor = openat(parent, name, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else { throw LocalRunnerFailure.unavailable }
        do { return try retain(descriptor, parent: parent, name: name, type: S_IFDIR) }
        catch { close(descriptor); throw error }
    }

    private func retain(_ descriptor: Int32, parent: Int32, name: String, type: mode_t) throws -> Int32 {
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0, metadata.st_mode & S_IFMT == type else {
            throw LocalRunnerFailure.unavailable
        }
        bindings.append(Binding(descriptor: descriptor, parent: parent, name: name,
            device: metadata.st_dev, inode: metadata.st_ino, type: type))
        descriptors.append(descriptor)
        return descriptor
    }

    func validateBindings() throws {
        for binding in bindings {
            var path = stat(), descriptor = stat()
            guard fstatat(binding.parent, binding.name, &path, AT_SYMLINK_NOFOLLOW) == 0,
                  fstat(binding.descriptor, &descriptor) == 0,
                  path.st_mode & S_IFMT == binding.type,
                  descriptor.st_mode & S_IFMT == binding.type,
                  path.st_dev == binding.device, path.st_ino == binding.inode,
                  descriptor.st_dev == binding.device, descriptor.st_ino == binding.inode else {
                throw LocalRunnerFailure.unavailable
            }
        }
    }

    func verifyModel(_ descriptor: Int32, control: LocalRunnerControl) throws -> Seal {
        let before = try Seal(descriptor)
        guard before.bytes == LocalModelRunnerContract.modelByteCount else { throw LocalRunnerFailure.incompatible }
        var digest = SHA256()
        var bytes = [UInt8](repeating: 0, count: 1_048_576)
        var offset: off_t = 0
        while offset < before.bytes {
            try control.check()
            let count = bytes.withUnsafeMutableBytes {
                pread(descriptor, $0.baseAddress, min($0.count, Int(before.bytes - offset)), offset)
            }
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { throw LocalRunnerFailure.unavailable }
            digest.update(data: Data(bytes.prefix(count)))
            offset += off_t(count)
        }
        guard before == (try Seal(descriptor)),
              digest.finalize().map({ String(format: "%02x", $0) }).joined() == LocalModelRunnerContract.modelSHA256 else {
            throw LocalRunnerFailure.incompatible
        }
        try validateBindings()
        return before
    }

    /// Upstream's unsigned framework SHA is provenance, not a packaged-code
    /// hash after signing. The owned app seal authenticates the embedded runtime.
    func verifyOwnedRuntime(control: LocalRunnerControl) throws {
        try control.check()
        let expected = applicationURL.appendingPathComponent("Contents/Frameworks/llama.framework/Versions/A/llama")
            .resolvingSymlinksInPath().path
        let applicationRoot = applicationURL.resolvingSymlinksInPath().path
        // Normal contained framework Versions symlinks are valid. A link to an
        // external library cannot become owned merely by resolving both paths.
        guard expected.hasPrefix(applicationRoot + "/") else { throw LocalRunnerFailure.incompatible }
        var loaded: [String] = []
        for index in 0..<_dyld_image_count() {
            if let name = _dyld_get_image_name(index) {
                let path = String(cString: name)
                if path.contains("llama.framework/"), path.hasSuffix("/llama") {
                    loaded.append(URL(fileURLWithPath: path).resolvingSymlinksInPath().path)
                }
            }
        }
        guard loaded == [expected] else { throw LocalRunnerFailure.incompatible }
        let current = try Self.currentIdentity()
        let runner = try Self.identity(at: executableURL)
        let application = try Self.identity(at: applicationURL)
        guard current == runner, current.identifier == LocalModelRunnerContract.runnerSigningIdentifier,
              application.identifier == "dev.pxestudio.app", !current.linkerSigned, !application.linkerSigned else {
            throw LocalRunnerFailure.incompatible
        }
        if let team = application.team, !team.isEmpty {
            guard !application.adHoc, !current.adHoc, current.team == team else { throw LocalRunnerFailure.incompatible }
        } else {
            guard application.adHoc, current.adHoc, current.team == nil else { throw LocalRunnerFailure.incompatible }
        }
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(applicationURL as CFURL, [], &staticCode) == errSecSuccess,
              let staticCode,
              SecStaticCodeCheckValidity(staticCode, SecCSFlags(rawValue:
                kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode), nil) == errSecSuccess else {
            throw LocalRunnerFailure.incompatible
        }
        try control.check()
        try validateBindings()
    }

    private struct CodeIdentity: Equatable {
        let identifier: String
        let team: String?
        let cdHash: Data
        let flags: UInt32
        var adHoc: Bool { flags & 0x2 != 0 }
        var linkerSigned: Bool { flags & 0x20000 != 0 }
    }
    private static func currentIdentity() throws -> CodeIdentity {
        var code: SecCode?, staticCode: SecStaticCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else {
            throw LocalRunnerFailure.incompatible
        }
        return try identity(staticCode)
    }
    private static func identity(at url: URL) throws -> CodeIdentity {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else {
            throw LocalRunnerFailure.incompatible
        }
        return try identity(code)
    }
    private static func identity(_ code: SecStaticCode) throws -> CodeIdentity {
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let dictionary = information as? [String: Any],
              let identifier = dictionary[kSecCodeInfoIdentifier as String] as? String,
              let hash = dictionary[kSecCodeInfoUnique as String] as? Data,
              let flags = dictionary[kSecCodeInfoFlags as String] as? NSNumber else {
            throw LocalRunnerFailure.incompatible
        }
        return CodeIdentity(identifier: identifier, team: dictionary[kSecCodeInfoTeamIdentifier as String] as? String,
            cdHash: hash, flags: flags.uint32Value)
    }
    private static func validateComponent(_ value: String) throws {
        guard !value.isEmpty, value != ".", value != "..", !value.contains("/"), !value.contains("\0") else {
            throw LocalRunnerFailure.incompatible
        }
    }
}
