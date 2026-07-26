import Foundation
import PXECore

public actor BootScriptPublisher {
    public let libraryRoot: URL

    public init(libraryRoot: URL) {
        self.libraryRoot = libraryRoot.standardizedFileURL
    }

    /// Publishes scripts atomically and advertises only catalog entries that are explicitly Ready.
    public func publish(catalog: ImageCatalog, serverAddress: String, httpPort: Int) throws {
        let endpoint = try PXECore.HTTPServerEndpoint(
            address: PXECore.IPv4Address(serverAddress),
            port: httpPort
        )
        let bootRoot = libraryRoot.appendingPathComponent("Boot", isDirectory: true)
        let imageScriptsRoot = bootRoot.appendingPathComponent("Images", isDirectory: true)
        try FileManager.default.createDirectory(at: imageScriptsRoot, withIntermediateDirectories: true)

        var menuEntries: [PXECore.IPXEMenuEntry] = []
        var retainedFilenames = Set<String>()
        for image in catalog.images where image.state == .ready {
            let readiness = BootReadinessValidator().assess(
                image: image,
                libraryRoot: libraryRoot,
                endpoint: endpoint,
                requireRecordedIntegrity: true
            )
            guard readiness.isReady,
                  let bootEntry = try BootImageScriptFactory.makeBootEntry(
                      image,
                      endpoint: endpoint,
                      libraryRoot: libraryRoot
                  ) else { continue }
            let script = try PXECore.IPXEScriptRenderer.renderBootScript(endpoint: endpoint, entry: bootEntry)
            let filename = "\(image.id.uuidString).ipxe"
            try atomicWrite(script, to: imageScriptsRoot.appendingPathComponent(filename))
            retainedFilenames.insert(filename)
            menuEntries.append(try PXECore.IPXEMenuEntry(
                id: "image-\(image.id.uuidString.lowercased())",
                title: image.classification.displayName,
                subtitle: image.classification.version,
                scriptPath: PXECore.ManagedRelativePath("boot/image/\(filename)")
            ))
        }

        let menu = try PXECore.IPXEScriptRenderer.renderMenu(
            endpoint: endpoint,
            entries: menuEntries,
            title: "PXE Studio",
            defaultEntryID: menuEntries.first?.id
        )
        try atomicWrite(menu, to: bootRoot.appendingPathComponent("menu.ipxe"))

        if let contents = try? FileManager.default.contentsOfDirectory(at: imageScriptsRoot, includingPropertiesForKeys: nil) {
            for url in contents where url.pathExtension == "ipxe" && !retainedFilenames.contains(url.lastPathComponent) {
                try? FileManager.default.removeItem(at: url)
            }
        }
        try makeReadOnlyTree(bootRoot)
    }

    private func atomicWrite(_ text: String, to destination: URL) throws {
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let temporary = destination.deletingLastPathComponent()
            .appendingPathComponent(".\(destination.lastPathComponent).\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: temporary) }
        try Data(text.utf8).write(to: temporary, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: temporary.path)
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: temporary)
        } else {
            try FileManager.default.moveItem(at: temporary, to: destination)
        }
    }

    private func makeReadOnlyTree(_ root: URL) throws {
        let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path)
        while let url = enumerator?.nextObject() as? URL {
            let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            try FileManager.default.setAttributes(
                [.posixPermissions: isDirectory ? 0o755 : 0o644],
                ofItemAtPath: url.path
            )
        }
    }
}
