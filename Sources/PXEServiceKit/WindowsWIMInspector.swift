import Darwin
import Foundation
import PXECore

/// Metadata read from a WIM's XML resource. This does not verify its file payloads
/// or establish that an image can boot or install on a particular client.
public struct WindowsWIMInspection: Sendable, Equatable {
    public let imageCount: Int
    /// The header's one-based boot image index, or zero when none is declared.
    public let bootIndex: Int
    public let entries: [WindowsWIMImageInspection]

    public var bootImage: WindowsWIMImageInspection? {
        entries.first { $0.index == bootIndex }
    }
}

public struct WindowsWIMImageInspection: Sendable, Equatable {
    public let index: Int
    public let name: String?
    public let architecture: MachineArchitecture
    public let architectureCode: UInt16?
    public let editionID: String?
    public let installationType: String?
    public let versionMajor: UInt32?
    public let versionMinor: UInt32?
    public let build: UInt32?
    public let servicingBuild: UInt32?
    /// The explicit DEFAULT record, without choosing among listed languages.
    public let defaultLanguage: String?
    /// The default, or first listed language for presentation only.
    public let language: String?
    public let languages: [String]

    public var isWindowsPE: Bool { installationType == "WindowsPE" }
}

public enum WindowsWIMInspectionError: Error, LocalizedError, Sendable, Equatable {
    case unreadableFile
    case unsafeFile
    case writableDescriptor
    case invalidHeader
    case unsupportedVersion
    case splitImage
    case invalidXMLResource
    case unsupportedXMLResource
    case metadataLimitExceeded
    case invalidXML
    case unsafeXML
    case inconsistentImages
    case fileChanged

    public var errorDescription: String? {
        switch self {
        case .unreadableFile: "The Windows image metadata could not be read."
        case .unsafeFile: "Windows image inspection requires a regular file without a symbolic link."
        case .writableDescriptor: "Windows image inspection requires a read-only file handle."
        case .invalidHeader: "The Windows image has an invalid WIM header."
        case .unsupportedVersion: "This Windows image format version is not supported."
        case .splitImage: "Split Windows images require a separate preparation workflow."
        case .invalidXMLResource: "The Windows image metadata resource is missing or invalid."
        case .unsupportedXMLResource: "Compressed or unsupported Windows metadata cannot be inspected safely."
        case .metadataLimitExceeded: "The Windows image metadata exceeds the inspection limits."
        case .invalidXML: "The Windows image metadata is malformed."
        case .unsafeXML: "The Windows image metadata contains unsupported declarations."
        case .inconsistentImages: "The Windows image indexes do not match the WIM header."
        case .fileChanged: "The Windows image changed during inspection. Inspect it again."
        }
    }
}

/// Reads only the fixed WIM header and bounded, uncompressed XML metadata.
/// Format references: upstream wimlib's include/wimlib/header.h and resource.h,
/// and src/xml.c. There is no dependency on or invocation of wimlib.
public enum WindowsWIMInspector {
    public static let maximumXMLBytes = 4 * 1_024 * 1_024
    public static let maximumImageCount = 256
    private static let headerSize = 208

    public static func inspect(at url: URL) throws -> WindowsWIMInspection {
        guard url.isFileURL, !url.path.utf8.contains(0) else {
            throw WindowsWIMInspectionError.unsafeFile
        }
        let descriptor = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard descriptor >= 0 else {
            throw errno == ELOOP ? WindowsWIMInspectionError.unsafeFile : .unreadableFile
        }
        defer { Darwin.close(descriptor) }
        return try inspect(descriptor: descriptor)
    }

    /// Inspects the caller's already-authorized file without reopening its path.
    /// An owned duplicate keeps that same open file alive during inspection.
    /// The caller's handle remains open and its file position is unchanged.
    public static func inspect(fileHandle: FileHandle) throws -> WindowsWIMInspection {
        let descriptor = fcntl(fileHandle.fileDescriptor, F_DUPFD_CLOEXEC, 0)
        guard descriptor >= 0 else { throw WindowsWIMInspectionError.unreadableFile }
        defer { Darwin.close(descriptor) }
        return try inspect(descriptor: descriptor)
    }

    private static func inspect(descriptor: Int32) throws -> WindowsWIMInspection {
        let descriptorFlags = fcntl(descriptor, F_GETFL)
        guard descriptorFlags >= 0 else { throw WindowsWIMInspectionError.unreadableFile }
        guard descriptorFlags & O_ACCMODE == O_RDONLY else {
            throw WindowsWIMInspectionError.writableDescriptor
        }
        var before = stat()
        guard fstat(descriptor, &before) == 0 else { throw WindowsWIMInspectionError.unreadableFile }
        guard before.st_mode & S_IFMT == S_IFREG else { throw WindowsWIMInspectionError.unsafeFile }
        guard before.st_size >= headerSize else { throw WindowsWIMInspectionError.invalidHeader }

        let header = try read(descriptor, offset: 0, count: headerSize)
        guard Array(header.prefix(8)) == [0x4D, 0x53, 0x57, 0x49, 0x4D, 0, 0, 0],
              integer(header, at: 8, bytes: 4) == headerSize else {
            throw WindowsWIMInspectionError.invalidHeader
        }
        let version = integer(header, at: 12, bytes: 4)
        guard version == 0x10D00 || version == 0xE00 else {
            throw WindowsWIMInspectionError.unsupportedVersion
        }
        let flags = integer(header, at: 16, bytes: 4)
        guard flags & 0x08 == 0,
              integer(header, at: 40, bytes: 2) == 1,
              integer(header, at: 42, bytes: 2) == 1 else {
            throw WindowsWIMInspectionError.splitImage
        }
        guard flags & 0x40 == 0 else { throw WindowsWIMInspectionError.invalidHeader }
        let imageCount = integer(header, at: 44, bytes: 4)
        let bootIndex = integer(header, at: 120, bytes: 4)
        guard imageCount > 0, imageCount <= maximumImageCount else {
            throw WindowsWIMInspectionError.metadataLimitExceeded
        }
        guard bootIndex <= imageCount else { throw WindowsWIMInspectionError.inconsistentImages }

        // A resource descriptor has a 56-bit stored length and an 8-bit flag byte.
        let xmlSize = integer(header, at: 72, bytes: 7)
        let xmlFlags = header[79]
        let xmlOffset = integer(header, at: 80, bytes: 8)
        let uncompressedSize = integer(header, at: 88, bytes: 8)
        guard xmlFlags == 0 || xmlFlags == 0x02 else {
            throw WindowsWIMInspectionError.unsupportedXMLResource
        }
        guard xmlSize > 0, xmlSize <= maximumXMLBytes else {
            throw WindowsWIMInspectionError.metadataLimitExceeded
        }
        let fileSize = UInt64(before.st_size)
        guard xmlSize == uncompressedSize, xmlSize.isMultiple(of: 2),
              xmlOffset >= headerSize, xmlOffset <= fileSize,
              xmlSize <= fileSize - xmlOffset else {
            throw WindowsWIMInspectionError.invalidXMLResource
        }
        let xml = try read(descriptor, offset: xmlOffset, count: Int(xmlSize))
        let inspection = try parse(xml: xml, imageCount: Int(imageCount), bootIndex: Int(bootIndex))
        var after = stat()
        guard fstat(descriptor, &after) == 0 else { throw WindowsWIMInspectionError.unreadableFile }
        guard before.st_dev == after.st_dev, before.st_ino == after.st_ino,
              before.st_size == after.st_size, before.st_mode == after.st_mode,
              before.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec,
              before.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec,
              before.st_ctimespec.tv_sec == after.st_ctimespec.tv_sec,
              before.st_ctimespec.tv_nsec == after.st_ctimespec.tv_nsec else {
            throw WindowsWIMInspectionError.fileChanged
        }
        return inspection
    }

    private static func read(_ descriptor: Int32, offset: UInt64, count: Int) throws -> [UInt8] {
        guard offset <= UInt64(Int64.max) - UInt64(count) else {
            throw WindowsWIMInspectionError.invalidXMLResource
        }
        var bytes = [UInt8](repeating: 0, count: count)
        var completed = 0
        while completed < count {
            let result = bytes.withUnsafeMutableBytes {
                Darwin.pread(descriptor, $0.baseAddress!.advanced(by: completed), count - completed,
                             off_t(offset + UInt64(completed)))
            }
            if result < 0, errno == EINTR { continue }
            guard result > 0 else { throw WindowsWIMInspectionError.unreadableFile }
            completed += result
        }
        return bytes
    }

    private static func integer(_ bytes: [UInt8], at offset: Int, bytes count: Int) -> UInt64 {
        (0..<count).reduce(0) { $0 | UInt64(bytes[offset + $1]) << (8 * $1) }
    }

    private static func parse(xml: [UInt8], imageCount: Int, bootIndex: Int) throws -> WindowsWIMInspection {
        // WIM XML is UTF-16LE. Decode before allowing an XML parser to process it
        // so a DTD cannot expand entities before delegate limits are reached.
        guard xml.count.isMultiple(of: 2), !xml.starts(with: [0xFE, 0xFF]) else {
            throw WindowsWIMInspectionError.invalidXML
        }
        let start = xml.starts(with: [0xFF, 0xFE]) ? 2 : 0
        var units: [UInt16] = []
        units.reserveCapacity((xml.count - start) / 2)
        var offset = start
        while offset < xml.count {
            let unit = UInt16(xml[offset]) | UInt16(xml[offset + 1]) << 8
            guard unit != 0, !(0xDC00...0xDFFF).contains(unit) else {
                throw WindowsWIMInspectionError.invalidXML
            }
            units.append(unit)
            offset += 2
            if (0xD800...0xDBFF).contains(unit) {
                guard offset + 1 < xml.count else { throw WindowsWIMInspectionError.invalidXML }
                let low = UInt16(xml[offset]) | UInt16(xml[offset + 1]) << 8
                guard (0xDC00...0xDFFF).contains(low) else { throw WindowsWIMInspectionError.invalidXML }
                units.append(low)
                offset += 2
            }
        }
        let document = String(decoding: units, as: UTF16.self)
        let declarations = document.uppercased()
        guard !declarations.contains("<!DOCTYPE"), !declarations.contains("<!ENTITY") else {
            throw WindowsWIMInspectionError.unsafeXML
        }
        let delegate = WIMMetadataXMLDelegate(imageCount: imageCount)
        // Force the parser to see exactly the UTF-16LE document checked above;
        // it must not auto-detect a different encoding from the original bytes.
        var canonicalXML = Data([0xFF, 0xFE])
        guard let encoded = document.data(using: .utf16LittleEndian) else {
            throw WindowsWIMInspectionError.invalidXML
        }
        canonicalXML.append(encoded)
        let parser = XMLParser(data: canonicalXML)
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = delegate
        let parsed = parser.parse()
        if let failure = delegate.failure { throw failure }
        guard parsed, delegate.rootSeen, delegate.frames.isEmpty else {
            throw WindowsWIMInspectionError.invalidXML
        }
        guard delegate.entries.count == imageCount,
              Set(delegate.entries.map(\.index)) == Set(1...imageCount) else {
            throw WindowsWIMInspectionError.inconsistentImages
        }
        return WindowsWIMInspection(imageCount: imageCount, bootIndex: bootIndex,
                                    entries: delegate.entries.sorted { $0.index < $1.index })
    }
}

private final class WIMMetadataXMLDelegate: NSObject, XMLParserDelegate {
    struct Frame {
        let name: String
        var text = ""
        var hasChildren = false
    }
    struct Image {
        let index: Int
        var fields: [String: String] = [:]
        var languages: [String] = []
        var containers: Set<String> = []
    }
    private let imageCount: Int
    private var nodeCount = 0
    private var textBytes = 0
    private var image: Image?
    var frames: [Frame] = []
    var rootSeen = false
    var entries: [WindowsWIMImageInspection] = []
    var failure: WindowsWIMInspectionError?

    init(imageCount: Int) { self.imageCount = imageCount }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        guard failure == nil else { return }
        nodeCount += 1
        guard nodeCount <= 16_384, frames.count < 16, elementName.utf8.count <= 128,
              attributeDict.count <= 16,
              attributeDict.allSatisfy({ $0.key.utf8.count <= 128 && $0.value.utf8.count <= 16_384 }) else {
            fail(.metadataLimitExceeded, parser); return
        }
        if frames.isEmpty {
            guard elementName == "WIM", !rootSeen else { fail(.invalidXML, parser); return }
            rootSeen = true
        } else {
            frames[frames.count - 1].hasChildren = true
        }
        frames.append(Frame(name: elementName))
        let path = frames.map(\.name).joined(separator: "/")
        if elementName == "IMAGE" {
            guard path == "WIM/IMAGE", image == nil,
                  let rawIndex = attributeDict["INDEX"],
                  let index = number(rawIndex), index > 0, index <= imageCount else {
                fail(.inconsistentImages, parser); return
            }
            image = Image(index: Int(index))
        } else if path == "WIM/ESD/ENCRYPTED" {
            fail(.unsafeXML, parser)
        } else if ["WIM/IMAGE/WINDOWS", "WIM/IMAGE/WINDOWS/VERSION",
                   "WIM/IMAGE/WINDOWS/LANGUAGES"].contains(path), image != nil {
            guard image!.containers.insert(path).inserted else { fail(.invalidXML, parser); return }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { append(string, parser) }
    func parser(_ parser: XMLParser, foundIgnorableWhitespace whitespaceString: String) {
        append(whitespaceString, parser)
    }
    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard let text = String(data: CDATABlock, encoding: .utf8) else {
            fail(.invalidXML, parser); return
        }
        append(text, parser)
    }

    private func append(_ string: String, _ parser: XMLParser) {
        guard failure == nil, !frames.isEmpty else { return }
        textBytes += string.utf8.count
        let last = frames.count - 1
        guard textBytes <= 1_024 * 1_024,
              frames[last].text.utf8.count + string.utf8.count <= 16_384 else {
            fail(.metadataLimitExceeded, parser); return
        }
        frames[last].text += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        guard failure == nil, let frame = frames.last, frame.name == elementName else { return }
        let path = frames.map(\.name).dropFirst(2).joined(separator: "/")
        let text = frame.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let fields: Set<String> = ["NAME", "WINDOWS/ARCH", "WINDOWS/EDITIONID",
            "WINDOWS/INSTALLATIONTYPE", "WINDOWS/VERSION/MAJOR", "WINDOWS/VERSION/MINOR",
            "WINDOWS/VERSION/BUILD", "WINDOWS/VERSION/SPBUILD", "WINDOWS/LANGUAGES/DEFAULT"]
        if image != nil, fields.contains(path) {
            guard !frame.hasChildren, image!.fields[path] == nil else { fail(.invalidXML, parser); return }
            image!.fields[path] = text
        } else if image != nil, path == "WINDOWS/LANGUAGES/LANGUAGE" {
            guard !frame.hasChildren, !text.isEmpty, image!.languages.count < 64,
                  !image!.languages.contains(text) else { fail(.invalidXML, parser); return }
            image!.languages.append(text)
        }
        frames.removeLast()
        if elementName == "IMAGE", let current = image {
            do {
                let entry = try makeEntry(current)
                guard !entries.contains(where: { $0.index == entry.index }) else {
                    fail(.inconsistentImages, parser); return
                }
                entries.append(entry)
                image = nil
            } catch let error as WindowsWIMInspectionError { fail(error, parser) }
            catch { fail(.invalidXML, parser) }
        }
    }

    private func makeEntry(_ image: Image) throws -> WindowsWIMImageInspection {
        func field(_ key: String) -> String? {
            guard let value = image.fields[key], !value.isEmpty else { return nil }
            return value
        }
        func numeric(_ key: String) throws -> UInt32? {
            guard let value = image.fields[key] else { return nil }
            guard let result = number(value) else { throw WindowsWIMInspectionError.invalidXML }
            return result
        }
        let architecture = try numeric("WINDOWS/ARCH")
        guard architecture == nil || architecture! <= UInt16.max else {
            throw WindowsWIMInspectionError.invalidXML
        }
        let mapped: MachineArchitecture
        switch architecture {
        case 0: mapped = .i386
        case 9: mapped = .x86_64
        case 12: mapped = .arm64
        default: mapped = .unknown
        }
        let defaultLanguage = field("WINDOWS/LANGUAGES/DEFAULT")
        if let defaultLanguage, !image.languages.contains(defaultLanguage) {
            throw WindowsWIMInspectionError.invalidXML
        }
        return try WindowsWIMImageInspection(
            index: image.index, name: field("NAME"), architecture: mapped,
            architectureCode: architecture.map(UInt16.init), editionID: field("WINDOWS/EDITIONID"),
            installationType: field("WINDOWS/INSTALLATIONTYPE"),
            versionMajor: numeric("WINDOWS/VERSION/MAJOR"), versionMinor: numeric("WINDOWS/VERSION/MINOR"),
            build: numeric("WINDOWS/VERSION/BUILD"), servicingBuild: numeric("WINDOWS/VERSION/SPBUILD"),
            defaultLanguage: defaultLanguage, language: defaultLanguage ?? image.languages.first,
            languages: image.languages
        )
    }

    private func number(_ text: String) -> UInt32? {
        guard !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return UInt32(text)
    }

    func parser(_ parser: XMLParser, resolveExternalEntityName name: String, systemID: String?) -> Data? {
        fail(.unsafeXML, parser); return nil
    }

    private func fail(_ error: WindowsWIMInspectionError, _ parser: XMLParser) {
        if failure == nil { failure = error }
        parser.abortParsing()
    }
}
