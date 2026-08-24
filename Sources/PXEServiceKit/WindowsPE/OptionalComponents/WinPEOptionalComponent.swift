import Foundation

public struct WinPEOptionalComponentID: RawRepresentable, Codable, Hashable, Sendable, Comparable {
    public let rawValue: String

    public init?(rawValue: String) {
        let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.hasPrefix("WinPE-"),
              (6...80).contains(value.utf8.count),
              value.unicodeScalars.allSatisfy({ scalar in
                  scalar.properties.isAlphabetic || scalar.properties.numericType != nil || scalar == "-"
              }) else {
            return nil
        }
        self.rawValue = value
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue.localizedStandardCompare(rhs.rawValue) == .orderedAscending
    }
}

public enum WinPEArchitecture: String, Codable, CaseIterable, Hashable, Sendable {
    case amd64
    case arm64
}

public enum WinPEComponentLocalization: String, Codable, Hashable, Sendable {
    case neutralOnly
    case languagePackOptional
    case languagePackRequired
}

public struct WinPEOptionalComponentDescriptor: Codable, Hashable, Sendable {
    public let id: WinPEOptionalComponentID
    public let dependencies: Set<WinPEOptionalComponentID>
    public let localization: WinPEComponentLocalization
    public let purpose: String

    public init(
        id: WinPEOptionalComponentID,
        dependencies: Set<WinPEOptionalComponentID> = [],
        localization: WinPEComponentLocalization = .languagePackOptional,
        purpose: String
    ) throws {
        guard !purpose.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !dependencies.contains(id) else {
            throw WinPEOptionalComponentError.invalidDescriptor(id.rawValue)
        }
        self.id = id
        self.dependencies = dependencies
        self.localization = localization
        self.purpose = purpose
    }
}

public enum WinPEOptionalComponentError: Error, LocalizedError, Equatable, Sendable {
    case invalidDescriptor(String)
    case unknownComponent(String)
    case dependencyCycle([String])
    case missingArtifact(String)
    case invalidArtifact(String)
    case hashMismatch(String)
    case languagePackRequired(String)

    public var errorDescription: String? {
        switch self {
        case .invalidDescriptor(let id): "The WinPE optional-component descriptor is invalid: \(id)."
        case .unknownComponent(let id): "The WinPE optional-component catalog does not contain \(id)."
        case .dependencyCycle(let ids): "The WinPE optional-component dependency graph contains a cycle: \(ids.joined(separator: " → "))."
        case .missingArtifact(let id): "The servicing source has no exact CAB artifact for \(id)."
        case .invalidArtifact(let path): "The WinPE CAB artifact is invalid or outside its declared source root: \(path)."
        case .hashMismatch(let path): "The WinPE CAB artifact does not match its declared SHA-256: \(path)."
        case .languagePackRequired(let id): "The WinPE component \(id) requires a matching language CAB."
        }
    }
}
