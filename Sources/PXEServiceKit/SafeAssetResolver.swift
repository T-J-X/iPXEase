import Foundation

public struct SafeAssetResolver: Sendable {
    public let root: URL
    private let canonicalRoot: URL

    public init(root: URL) throws {
        guard root.isFileURL else {
            throw ServiceError.unsafePath("The asset root must be a local file URL.")
        }
        let canonical = root.standardizedFileURL.resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: canonical.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw ServiceError.unsafePath("The asset root does not exist or is not a directory.")
        }
        self.root = root.standardizedFileURL
        self.canonicalRoot = canonical
    }

    /// Resolves an already URL-decoded relative path and rejects traversal, metadata, and symlink escapes.
    public func resolve(relativePath: String, requireRegularFile: Bool = true) throws -> URL {
        guard !relativePath.isEmpty, !relativePath.hasPrefix("/"), !relativePath.contains("\0") else {
            throw ServiceError.unsafePath("Asset paths must be non-empty relative paths.")
        }

        let components = relativePath.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard components.allSatisfy({ component in
            !component.isEmpty && component != "." && component != ".." && !component.hasPrefix(".") && !component.contains("\\")
        }) else {
            throw ServiceError.unsafePath("Asset path contains a forbidden component.")
        }

        let candidate = components.reduce(canonicalRoot) { partial, component in
            partial.appendingPathComponent(component, isDirectory: false)
        }.standardizedFileURL.resolvingSymlinksInPath()

        let rootPath = canonicalRoot.path.hasSuffix("/") ? canonicalRoot.path : canonicalRoot.path + "/"
        guard candidate.path.hasPrefix(rootPath) else {
            throw ServiceError.unsafePath("Asset path escapes the managed library.")
        }

        if requireRegularFile {
            let values = try candidate.resourceValues(forKeys: [.isRegularFileKey, .isReadableKey])
            guard values.isRegularFile == true, values.isReadable == true else {
                throw ServiceError.unsafePath("Asset is not a readable regular file.")
            }
        }
        return candidate
    }
}
