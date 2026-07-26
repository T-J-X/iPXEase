import Foundation

public enum ContentPathError: Error, Equatable, Sendable, CustomStringConvertible {
    case empty
    case absolute(String)
    case malformedPercentEncoding(String)
    case traversal(String)
    case hiddenComponent(String)
    case metadataComponent(String)
    case invalidCharacter(String)
    case invalidRoot(String)
    case outsideRoot(String)
    case doesNotExist(String)

    public var description: String {
        switch self {
        case .empty: "The content path is empty"
        case .absolute(let value): "Absolute content paths are not allowed: \(value)"
        case .malformedPercentEncoding(let value): "Malformed percent encoding: \(value)"
        case .traversal(let value): "Path traversal is not allowed: \(value)"
        case .hiddenComponent(let value): "Hidden path components are not allowed: \(value)"
        case .metadataComponent(let value): "Metadata paths are not allowed: \(value)"
        case .invalidCharacter(let value): "Invalid character in content path: \(value)"
        case .invalidRoot(let value): "Invalid managed content root: \(value)"
        case .outsideRoot(let value): "Resolved path escapes the managed root: \(value)"
        case .doesNotExist(let value): "Content path does not exist: \(value)"
        }
    }
}

/// A validated, slash-separated path relative to an application-managed content root.
public struct ManagedRelativePath: Codable, Hashable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init(
        rawValue: String,
        percentEncoded: Bool = false,
        allowHiddenComponents: Bool = false
    ) throws {
        let decoded: String
        if percentEncoded {
            guard let value = rawValue.removingPercentEncoding else {
                throw ContentPathError.malformedPercentEncoding(rawValue)
            }
            decoded = value
        } else {
            decoded = rawValue
        }

        guard !decoded.isEmpty else { throw ContentPathError.empty }
        guard !decoded.hasPrefix("/"), !decoded.hasPrefix("~") else {
            throw ContentPathError.absolute(decoded)
        }
        guard !decoded.contains("\\"),
              !decoded.contains("\0"),
              !decoded.contains("\r"),
              !decoded.contains("\n"),
              !decoded.contains("?"),
              !decoded.contains("#") else {
            throw ContentPathError.invalidCharacter(decoded)
        }

        let components = decoded.split(separator: "/", omittingEmptySubsequences: false)
        guard !components.isEmpty else { throw ContentPathError.empty }
        for componentSlice in components {
            let component = String(componentSlice)
            guard !component.isEmpty else { throw ContentPathError.traversal(decoded) }
            guard component != ".", component != ".." else {
                throw ContentPathError.traversal(decoded)
            }
            if component.caseInsensitiveCompare("__MACOSX") == .orderedSame ||
                component.caseInsensitiveCompare(".DS_Store") == .orderedSame {
                throw ContentPathError.metadataComponent(component)
            }
            if !allowHiddenComponents && component.hasPrefix(".") {
                throw ContentPathError.hiddenComponent(component)
            }
        }
        self.rawValue = components.map(String.init).joined(separator: "/")
    }

    public init(_ value: String, allowHiddenComponents: Bool = false) throws {
        try self.init(rawValue: value, allowHiddenComponents: allowHiddenComponents)
    }

    public var description: String { rawValue }
    public var components: [String] { rawValue.split(separator: "/").map(String.init) }
    public var lastComponent: String { components.last ?? rawValue }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        try self.init(rawValue: container.decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public func appending(_ component: String, allowHiddenComponents: Bool = false) throws -> Self {
        try Self(rawValue: rawValue + "/" + component, allowHiddenComponents: allowHiddenComponents)
    }
}

public struct ManagedContentRoot: Codable, Hashable, Sendable {
    public let url: URL

    public init(url: URL) throws {
        guard url.isFileURL, url.path.hasPrefix("/") else {
            throw ContentPathError.invalidRoot(url.absoluteString)
        }
        self.url = url.standardizedFileURL.resolvingSymlinksInPath()
    }

    private enum CodingKeys: String, CodingKey { case url }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(url: values.decode(URL.self, forKey: .url))
    }

    public func resolve(
        _ relativePath: ManagedRelativePath,
        mustExist: Bool = true,
        fileManager: FileManager = .default
    ) throws -> URL {
        let rootComponents = url.pathComponents
        var candidate = url
        for component in relativePath.components {
            candidate = candidate.appendingPathComponent(component, isDirectory: false)
                .standardizedFileURL
                .resolvingSymlinksInPath()
            let candidateComponents = candidate.pathComponents
            guard candidateComponents.count > rootComponents.count,
                  candidateComponents.prefix(rootComponents.count).elementsEqual(rootComponents) else {
                throw ContentPathError.outsideRoot(candidate.path)
            }
        }
        if mustExist && !fileManager.fileExists(atPath: candidate.path) {
            throw ContentPathError.doesNotExist(relativePath.rawValue)
        }
        return candidate
    }
}

public enum HTTPRequestPathNormalizer {
    /// Normalizes an HTTP origin-form request path and removes the required route prefix.
    public static func normalize(
        _ requestPath: String,
        removingPrefix prefix: String,
        allowHiddenComponents: Bool = false
    ) throws -> ManagedRelativePath {
        guard requestPath.hasPrefix("/"), prefix.hasPrefix("/") else {
            throw ContentPathError.absolute(requestPath)
        }
        let pathOnly = requestPath.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)[0]
        let normalizedPrefix = prefix.hasSuffix("/") ? prefix : prefix + "/"
        guard pathOnly.hasPrefix(normalizedPrefix) else {
            throw ContentPathError.outsideRoot(requestPath)
        }
        return try ManagedRelativePath(
            rawValue: String(pathOnly.dropFirst(normalizedPrefix.count)),
            percentEncoded: true,
            allowHiddenComponents: allowHiddenComponents
        )
    }
}
