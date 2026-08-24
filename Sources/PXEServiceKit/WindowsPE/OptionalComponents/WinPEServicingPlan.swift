import CryptoKit
import Foundation

public struct WinPECABArtifact: Codable, Hashable, Sendable {
    public let componentID: WinPEOptionalComponentID
    public let url: URL
    public let sha256: String
    public let language: String?

    public init(
        componentID: WinPEOptionalComponentID,
        url: URL,
        sha256: String,
        language: String? = nil
    ) throws {
        guard url.isFileURL,
              url.pathExtension.caseInsensitiveCompare("cab") == .orderedSame,
              sha256.utf8.count == 64,
              sha256.allSatisfy({ $0.isHexDigit && !$0.isUppercase }),
              language?.isEmpty != true else {
            throw WinPEOptionalComponentError.invalidArtifact(url.path)
        }
        self.componentID = componentID
        self.url = url.standardizedFileURL
        self.sha256 = sha256
        self.language = language
    }
}

public struct WinPEServicingStep: Codable, Hashable, Sendable {
    public let componentID: WinPEOptionalComponentID
    public let neutralCAB: WinPECABArtifact
    public let languageCAB: WinPECABArtifact?
}

public struct WinPEServicingPlan: Codable, Hashable, Sendable {
    public let architecture: WinPEArchitecture
    public let sourceRoot: URL
    public let steps: [WinPEServicingStep]

    public init(
        architecture: WinPEArchitecture,
        sourceRoot: URL,
        requested: Set<WinPEOptionalComponentID>,
        artifacts: [WinPECABArtifact],
        catalog: WinPEOptionalComponentCatalog = .microsoftADK
    ) throws {
        guard sourceRoot.isFileURL else {
            throw WinPEOptionalComponentError.invalidArtifact(sourceRoot.path)
        }
        let ordered = try WinPEOptionalComponentDependencyResolver(catalog: catalog)
            .resolve(requested: requested)
        let grouped = Dictionary(grouping: artifacts, by: \.componentID)
        var steps: [WinPEServicingStep] = []
        for descriptor in ordered {
            let candidates = grouped[descriptor.id] ?? []
            guard let neutral = candidates.first(where: { $0.language == nil }) else {
                throw WinPEOptionalComponentError.missingArtifact(descriptor.id.rawValue)
            }
            let language = candidates.first(where: { $0.language != nil })
            if descriptor.localization == .languagePackRequired, language == nil {
                throw WinPEOptionalComponentError.languagePackRequired(descriptor.id.rawValue)
            }
            steps.append(
                WinPEServicingStep(
                    componentID: descriptor.id,
                    neutralCAB: neutral,
                    languageCAB: descriptor.localization == .neutralOnly ? nil : language
                )
            )
        }
        self.architecture = architecture
        self.sourceRoot = sourceRoot.standardizedFileURL.resolvingSymlinksInPath()
        self.steps = steps
    }

    /// Validates exact local CAB identities. Authenticode verification remains
    /// a separate receipt produced by the qualified Windows servicing worker;
    /// this macOS planner never claims to replace Microsoft's signature stack.
    public func validateArtifacts() throws {
        for artifact in steps.flatMap({ [$0.neutralCAB] + [$0.languageCAB].compactMap { $0 } }) {
            let canonical = artifact.url.standardizedFileURL.resolvingSymlinksInPath()
            let prefix = sourceRoot.path.hasSuffix("/") ? sourceRoot.path : sourceRoot.path + "/"
            guard canonical.path.hasPrefix(prefix),
                  FileManager.default.isReadableFile(atPath: canonical.path),
                  let attributes = try? FileManager.default.attributesOfItem(atPath: canonical.path),
                  let size = attributes[.size] as? NSNumber,
                  (1...512 * 1_024 * 1_024).contains(size.intValue) else {
                throw WinPEOptionalComponentError.invalidArtifact(canonical.path)
            }
            let data = try Data(contentsOf: canonical, options: [.mappedIfSafe])
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard digest == artifact.sha256 else {
                throw WinPEOptionalComponentError.hashMismatch(canonical.path)
            }
        }
    }
}
