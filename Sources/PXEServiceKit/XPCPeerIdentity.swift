import Darwin
import Foundation
import PXECore
import Security

public struct XPCPeerPairManifest: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 2
    static let requiredArchitectures = ["arm64", "x86_64"]

    public var schemaVersion: Int
    public var applicationIdentifier: String
    public var applicationCDHashesByArchitecture: [String: String]
    public var helperIdentifier: String
    public var helperCDHashesByArchitecture: [String: String]

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        applicationIdentifier: String,
        applicationCDHashesByArchitecture: [String: String],
        helperIdentifier: String,
        helperCDHashesByArchitecture: [String: String]
    ) {
        self.schemaVersion = schemaVersion
        self.applicationIdentifier = applicationIdentifier
        self.applicationCDHashesByArchitecture = applicationCDHashesByArchitecture
        self.helperIdentifier = helperIdentifier
        self.helperCDHashesByArchitecture = helperCDHashesByArchitecture
    }

    public func validate() throws {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw ServiceError.invalidConfiguration(
                "The local helper pairing manifest has an unsupported schema version."
            )
        }
        guard applicationIdentifier == XPCPeerIdentityContract.applicationIdentifier,
              helperIdentifier == XPCPeerIdentityContract.helperIdentifier else {
            throw ServiceError.invalidConfiguration(
                "The local helper pairing manifest names an unexpected application or helper."
            )
        }
        guard Self.isExactUniversalCDHashSet(applicationCDHashesByArchitecture),
              Self.isExactUniversalCDHashSet(helperCDHashesByArchitecture) else {
            throw ServiceError.invalidConfiguration(
                "The local helper pairing manifest does not contain one exact code hash for each required architecture."
            )
        }
    }

    func orderedApplicationCDHashes() -> [String] {
        Self.requiredArchitectures.compactMap { applicationCDHashesByArchitecture[$0] }
    }

    func orderedHelperCDHashes() -> [String] {
        Self.requiredArchitectures.compactMap { helperCDHashesByArchitecture[$0] }
    }

    private static func isExactUniversalCDHashSet(_ values: [String: String]) -> Bool {
        Set(values.keys) == Set(requiredArchitectures)
            && values.values.allSatisfy(isValidCDHash)
            && Set(values.values).count == requiredArchitectures.count
    }

    private static func isValidCDHash(_ value: String) -> Bool {
        value.utf8.count == 40
            && value.utf8.allSatisfy { byte in
                (byte >= 48 && byte <= 57) || (byte >= 97 && byte <= 102)
            }
    }
}

struct XPCStaticCodeIdentity: Equatable, Sendable {
    var identifier: String
    var teamIdentifier: String?
    var cdHash: String
    var signatureFlags: UInt32

    var isAdHoc: Bool { signatureFlags & 0x0002 != 0 }
    var isLinkerSigned: Bool { signatureFlags & 0x20000 != 0 }
}

enum XPCPeerRole: Sendable {
    case application
    case helper
}

public enum XPCPeerIdentityContract {
    public static let applicationIdentifier = "dev.pxestudio.app"
    public static let helperIdentifier = "dev.pxestudio.daemon"
    public static let localPairURL = URL(
        fileURLWithPath: "/Library/Application Support/PXEase/peer-pair.plist"
    )

    static func developerRequirement(peerIdentifier: String, teamIdentifier: String) throws -> String {
        guard isValidSigningIdentifier(peerIdentifier),
              teamIdentifier.count == 10,
              teamIdentifier.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }) else {
            throw ServiceError.invalidConfiguration("The Developer ID peer identity is invalid.")
        }
        return "identifier \"\(peerIdentifier)\" and anchor apple generic and certificate leaf[subject.OU] = \"\(teamIdentifier)\""
    }

    static func localRequirement(
        current: XPCStaticCodeIdentity,
        peerRole: XPCPeerRole,
        inspectedPeer: XPCStaticCodeIdentity?,
        pair: XPCPeerPairManifest
    ) throws -> String {
        try pair.validate()
        let expectedCurrentIdentifier: String
        let expectedCurrentCDHashes: [String]
        let expectedPeerIdentifier: String
        let expectedPeerCDHashes: [String]
        switch peerRole {
        case .helper:
            expectedCurrentIdentifier = pair.applicationIdentifier
            expectedCurrentCDHashes = pair.orderedApplicationCDHashes()
            expectedPeerIdentifier = pair.helperIdentifier
            expectedPeerCDHashes = pair.orderedHelperCDHashes()
        case .application:
            expectedCurrentIdentifier = pair.helperIdentifier
            expectedCurrentCDHashes = pair.orderedHelperCDHashes()
            expectedPeerIdentifier = pair.applicationIdentifier
            expectedPeerCDHashes = pair.orderedApplicationCDHashes()
        }

        try requireExactAdHocIdentity(
            current,
            identifier: expectedCurrentIdentifier,
            cdHashes: expectedCurrentCDHashes,
            label: "current executable"
        )
        if let inspectedPeer {
            try requireExactAdHocIdentity(
                inspectedPeer,
                identifier: expectedPeerIdentifier,
                cdHashes: expectedPeerCDHashes,
                label: "bundled peer"
            )
        } else if peerRole == .helper {
            throw ServiceError.invalidConfiguration(
                "The local application did not inspect its exact bundled helper."
            )
        }

        let requirement = expectedPeerCDHashes
            .map { "cdhash H\"\($0)\"" }
            .joined(separator: " or ")
        try compileRequirement(requirement)
        return requirement
    }

    static func resolvedHelperRequirement(
        applicationBundleURL: URL = Bundle.main.bundleURL,
        pairURL: URL = localPairURL
    ) throws -> String {
        let current = try XPCStaticCodeInspector.currentIdentity()
        if let teamIdentifier = current.teamIdentifier, !teamIdentifier.isEmpty {
            guard current.identifier == applicationIdentifier else {
                throw ServiceError.invalidConfiguration(
                    "The signed application has an unexpected code-signing identifier."
                )
            }
            return try developerRequirement(
                peerIdentifier: helperIdentifier,
                teamIdentifier: teamIdentifier
            )
        }

        let pair = try XPCProtectedPairLoader.load(from: pairURL)
        let helperURL = applicationBundleURL
            .appendingPathComponent("Contents/Library/LaunchServices/PXEStudioDaemon")
        let helper = try XPCStaticCodeInspector.identity(at: helperURL)
        return try localRequirement(
            current: current,
            peerRole: .helper,
            inspectedPeer: helper,
            pair: pair
        )
    }

    static func resolvedApplicationRequirement(
        pairURL: URL = localPairURL
    ) throws -> String {
        let current = try XPCStaticCodeInspector.currentIdentity()
        if let teamIdentifier = current.teamIdentifier, !teamIdentifier.isEmpty {
            guard current.identifier == helperIdentifier else {
                throw ServiceError.invalidConfiguration(
                    "The signed helper has an unexpected code-signing identifier."
                )
            }
            return try developerRequirement(
                peerIdentifier: applicationIdentifier,
                teamIdentifier: teamIdentifier
            )
        }

        let pair = try XPCProtectedPairLoader.load(from: pairURL)
        return try localRequirement(
            current: current,
            peerRole: .application,
            inspectedPeer: nil,
            pair: pair
        )
    }

    static func currentDeveloperRequirement(peerIdentifier: String) throws -> String {
        let current = try XPCStaticCodeInspector.currentIdentity()
        guard let teamIdentifier = current.teamIdentifier, !teamIdentifier.isEmpty else {
            throw ServiceError.invalidConfiguration("The current executable is not signed with a team identity.")
        }
        return try developerRequirement(
            peerIdentifier: peerIdentifier,
            teamIdentifier: teamIdentifier
        )
    }

    static func impossibleRequirement(peerIdentifier: String) -> String {
        "identifier \"\(peerIdentifier)\" and anchor apple generic and certificate leaf[subject.OU] = \"UNCONFIGURED\""
    }

    private static func requireExactAdHocIdentity(
        _ identity: XPCStaticCodeIdentity,
        identifier: String,
        cdHashes: [String],
        label: String
    ) throws {
        guard identity.identifier == identifier,
              identity.teamIdentifier == nil,
              identity.isAdHoc,
              !identity.isLinkerSigned,
              cdHashes.contains(identity.cdHash) else {
            throw ServiceError.invalidConfiguration(
                "The \(label) does not match the exact local ad-hoc helper pairing."
            )
        }
    }

    private static func compileRequirement(_ value: String) throws {
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(value as CFString, [], &requirement) == errSecSuccess,
              requirement != nil else {
            throw ServiceError.invalidConfiguration("The exact local peer requirement is invalid.")
        }
    }

    private static func isValidSigningIdentifier(_ value: String) -> Bool {
        !value.isEmpty
            && value.utf8.count <= 255
            && value.allSatisfy { character in
                character.isASCII && (character.isLetter || character.isNumber || ".-".contains(character))
            }
    }
}

enum XPCStaticCodeInspector {
    private static let adHocFlag: UInt32 = 0x0002
    private static let linkerSignedFlag: UInt32 = 0x20000

    static func currentIdentity() throws -> XPCStaticCodeIdentity {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else {
            throw ServiceError.invalidConfiguration("The current executable's signing identity is unavailable.")
        }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else {
            throw ServiceError.invalidConfiguration("The current executable's static signature is unavailable.")
        }
        return try identity(for: staticCode)
    }

    static func identity(at executableURL: URL) throws -> XPCStaticCodeIdentity {
        guard executableURL.isFileURL, executableURL.path.hasPrefix("/") else {
            throw ServiceError.invalidConfiguration("The peer executable path is not absolute and local.")
        }
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(executableURL as CFURL, [], &staticCode) == errSecSuccess,
              let staticCode else {
            throw ServiceError.invalidConfiguration("The peer executable has no inspectable code signature.")
        }
        return try identity(for: staticCode)
    }

    private static func identity(for staticCode: SecStaticCode) throws -> XPCStaticCodeIdentity {
        let validationFlags = SecCSFlags(
            rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate
        )
        guard SecStaticCodeCheckValidity(staticCode, validationFlags, nil) == errSecSuccess else {
            throw ServiceError.invalidConfiguration("The peer executable failed strict static-code validation.")
        }

        var information: CFDictionary?
        let informationFlags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(staticCode, informationFlags, &information) == errSecSuccess,
              let dictionary = information as? [CFString: Any],
              let identifier = dictionary[kSecCodeInfoIdentifier] as? String,
              let cdHashData = dictionary[kSecCodeInfoUnique] as? Data,
              let flags = dictionary[kSecCodeInfoFlags] as? NSNumber else {
            throw ServiceError.invalidConfiguration("The peer executable's signing metadata is incomplete.")
        }
        let cdHash = cdHashData.map { String(format: "%02x", $0) }.joined()
        guard !identifier.isEmpty, !cdHash.isEmpty else {
            throw ServiceError.invalidConfiguration("The peer executable's signing identity is empty.")
        }
        let signatureFlags = flags.uint32Value
        guard signatureFlags & linkerSignedFlag == 0 || signatureFlags & adHocFlag != 0 else {
            throw ServiceError.invalidConfiguration("A linker-only signature cannot identify an XPC peer.")
        }
        return XPCStaticCodeIdentity(
            identifier: identifier,
            teamIdentifier: dictionary[kSecCodeInfoTeamIdentifier] as? String,
            cdHash: cdHash,
            signatureFlags: signatureFlags
        )
    }
}

enum XPCProtectedPairLoader {
    static let maximumManifestBytes = 16 * 1_024

    static func load(
        from url: URL,
        trustedOwner: uid_t = 0
    ) throws -> XPCPeerPairManifest {
        guard url.isFileURL, url.path.hasPrefix("/") else {
            throw ServiceError.invalidConfiguration("The local helper pairing path is not absolute and local.")
        }
        try validateProtectedDirectory(url.deletingLastPathComponent(), trustedOwner: trustedOwner)

        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            throw ServiceError.invalidConfiguration("The root-owned local helper pairing manifest is unavailable.")
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == trustedOwner,
              metadata.st_nlink == 1,
              metadata.st_mode & mode_t(0o022) == 0,
              metadata.st_size > 0,
              metadata.st_size <= off_t(maximumManifestBytes) else {
            throw ServiceError.invalidConfiguration(
                "The local helper pairing manifest is not a protected regular file."
            )
        }
        let data = try handle.readToEnd() ?? Data()
        guard data.count == Int(metadata.st_size) else {
            throw ServiceError.invalidConfiguration("The local helper pairing manifest changed while it was read.")
        }
        let pair: XPCPeerPairManifest
        do {
            pair = try PropertyListDecoder().decode(XPCPeerPairManifest.self, from: data)
        } catch {
            throw ServiceError.invalidConfiguration("The local helper pairing manifest is malformed.")
        }
        try pair.validate()
        return pair
    }

    private static func validateProtectedDirectory(_ url: URL, trustedOwner: uid_t) throws {
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == trustedOwner,
              metadata.st_mode & mode_t(0o022) == 0 else {
            throw ServiceError.invalidConfiguration(
                "The local helper pairing directory is not owner-controlled."
            )
        }
    }
}
