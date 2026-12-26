import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Bounded Windows WIM metadata inspection")
struct WindowsWIMInspectorTests {
    @Test("Boot and install indexes retain different Windows builds and all editions")
    func setupAndInstallMetadataAreIndependent() throws {
        try withFixture(xml: "<WIM>\(image(1, name: "Windows PE", edition: "WindowsPE", type: "WindowsPE", build: 26100))\(image(2, name: "Windows Setup", edition: "WindowsPE", type: "WindowsPE", build: 26100))</WIM>", imageCount: 2, bootIndex: 2) { url in
            let result = try WindowsWIMInspector.inspect(at: url)
            #expect(result.imageCount == 2)
            #expect(result.bootIndex == 2)
            let boot = try #require(result.bootImage)
            #expect(boot.index == 2)
            #expect(boot.isWindowsPE)
            #expect(boot.build == 26100)
            #expect(boot.servicingBuild == 9457)
        }
        let editions = ["Enterprise", "IoTEnterprise", "IoTEnterpriseK"]
        let xml = "<WIM>" + editions.enumerated().map {
            image($0.offset + 1, name: "Windows 11 \($0.element)", edition: $0.element)
        }.joined() + "</WIM>"
        try withFixture(xml: xml, imageCount: 3) { url in
            let original = try Data(contentsOf: url)
            let result = try WindowsWIMInspector.inspect(at: url)
            #expect(result.bootImage == nil)
            #expect(result.entries.map(\.index) == [1, 2, 3])
            #expect(result.entries.compactMap(\.editionID) == editions)
            #expect(result.entries.allSatisfy { $0.architecture == .x86_64 && !$0.isWindowsPE })
            #expect(result.entries.allSatisfy { $0.build == 26300 && $0.language == "en-US" })
            #expect(try Data(contentsOf: url) == original)
        }
    }

    @Test("Architecture comes from WIM metadata even when the name says amd64",
          arguments: [(UInt16(0), MachineArchitecture.i386), (9, .x86_64), (12, .arm64), (65535, .unknown)])
    func foreignArchitectureIsPreserved(code: UInt16, expected: MachineArchitecture) throws {
        try withFixture(xml: "<WIM>\(image(1, name: "Windows Setup (amd64)", architecture: code))</WIM>") { url in
            let entry = try #require(WindowsWIMInspector.inspect(at: url).entries.first)
            #expect(entry.architecture == expected)
            #expect(entry.architectureCode == code)
        }
    }

    @Test("Missing Windows fields do not acquire an architecture or version from the filename")
    func missingMetadataDoesNotGuess() throws {
        try withFixture(xml: "<WIM><IMAGE INDEX=\"1\"><NAME>Windows 11 x64</NAME></IMAGE></WIM>") { url in
            let entry = try #require(WindowsWIMInspector.inspect(at: url).entries.first)
            #expect(entry.architecture == .unknown)
            #expect(entry.architectureCode == nil)
            #expect(entry.build == nil)
            #expect(entry.editionID == nil)
            #expect(!entry.isWindowsPE)
        }
    }

    @Test("A multilingual list does not fabricate an explicit default", arguments: [false, true])
    func explicitDefaultLanguage(present: Bool) throws {
        let declaredDefault = present ? "<DEFAULT>de-DE</DEFAULT>" : ""
        let xml = "<WIM><IMAGE INDEX=\"1\"><WINDOWS><LANGUAGES><LANGUAGE>en-US</LANGUAGE><LANGUAGE>de-DE</LANGUAGE>\(declaredDefault)</LANGUAGES></WINDOWS></IMAGE></WIM>"
        try withFixture(xml: xml) { url in
            let entry = try #require(WindowsWIMInspector.inspect(at: url).entries.first)
            #expect(entry.languages == ["en-US", "de-DE"])
            #expect(entry.defaultLanguage == (present ? "de-DE" : nil))
            #expect(entry.language == (present ? "de-DE" : "en-US"))
        }
    }

    @Test("Solid ESD containers permit only their uncompressed metadata resource")
    func esdMetadataOnly() throws {
        try withFixture(xml: "<WIM>\(image(1))</WIM>", mutate: { header in
            put(0xE00, at: 12, bytes: 4, in: &header)
            put(0x80002, at: 16, bytes: 4, in: &header)
        }) { url in
            let result = try WindowsWIMInspector.inspect(at: url)
            #expect(result.entries.first?.build == 26300)
        }
    }

    @Test("WIM magic, declared header length and incomplete writes are rejected", arguments: [0, 1, 2])
    func corruptHeader(kind: Int) throws {
        try withFixture(xml: "<WIM>\(image(1))</WIM>", mutate: { header in
            switch kind {
            case 0: header[0] = 0
            case 1: put(128, at: 8, bytes: 4, in: &header)
            default: put(0x40, at: 16, bytes: 4, in: &header)
            }
        }) { url in
            #expect(throws: WindowsWIMInspectionError.invalidHeader) { try WindowsWIMInspector.inspect(at: url) }
        }
    }

    @Test("Split images require separate preparation", arguments: [0, 1, 2])
    func splitImages(kind: Int) throws {
        try withFixture(xml: "<WIM>\(image(1))</WIM>", mutate: { header in
            switch kind {
            case 0: put(2, at: 40, bytes: 2, in: &header)
            case 1: put(2, at: 42, bytes: 2, in: &header)
            default: put(0x08, at: 16, bytes: 4, in: &header)
            }
        }) { url in
            #expect(throws: WindowsWIMInspectionError.splitImage) { try WindowsWIMInspector.inspect(at: url) }
        }
    }

    @Test("Compressed, spanned, free and unknown XML resource flags are rejected",
          arguments: [UInt8(1), 4, 8, 16, 0x80])
    func unsupportedResourceFlags(flag: UInt8) throws {
        try withFixture(xml: "<WIM>\(image(1))</WIM>", mutate: { $0[79] = flag }) { url in
            #expect(throws: WindowsWIMInspectionError.unsupportedXMLResource) { try WindowsWIMInspector.inspect(at: url) }
        }
    }

    @Test("Resource offsets, stored lengths and decoded lengths must remain inside the file",
          arguments: [0, 1, 2, 3])
    func invalidResourceRanges(kind: Int) throws {
        try withFixture(xml: "<WIM>\(image(1))</WIM>", mutate: { header in
            switch kind {
            case 0: put(UInt64.max, at: 80, bytes: 8, in: &header)
            case 1: put(100, at: 80, bytes: 8, in: &header)
            case 2: put(100_000, at: 72, bytes: 7, in: &header); put(100_000, at: 88, bytes: 8, in: &header)
            default: put(4, at: 88, bytes: 8, in: &header)
            }
        }) { url in
            #expect(throws: WindowsWIMInspectionError.invalidXMLResource) { try WindowsWIMInspector.inspect(at: url) }
        }
    }

    @Test("Oversized declared metadata is refused before allocation")
    func declaredLimits() throws {
        for mutation in [0, 1] {
            try withFixture(xml: "<WIM>\(image(1))</WIM>", mutate: { header in
                if mutation == 0 {
                    put(UInt64(WindowsWIMInspector.maximumXMLBytes + 2), at: 72, bytes: 7, in: &header)
                } else {
                    put(UInt64(WindowsWIMInspector.maximumImageCount + 1), at: 44, bytes: 4, in: &header)
                }
            }) { url in
                #expect(throws: WindowsWIMInspectionError.metadataLimitExceeded) { try WindowsWIMInspector.inspect(at: url) }
            }
        }
    }

    @Test("Header counts, boot indexes and unique XML indexes must agree", arguments: [0, 1, 2, 3])
    func inconsistentIndexes(kind: Int) throws {
        let xml: String
        switch kind {
        case 0: xml = "<WIM>\(image(1))\(image(1))</WIM>"
        case 1: xml = "<WIM>\(image(2))</WIM>"
        case 2: xml = "<WIM><IMAGE INDEX=\"0\"/></WIM>"
        default: xml = "<WIM>\(image(1))</WIM>"
        }
        try withFixture(xml: xml, imageCount: kind == 0 ? 2 : 1, bootIndex: kind == 3 ? 2 : 0) { url in
            #expect(throws: WindowsWIMInspectionError.inconsistentImages) { try WindowsWIMInspector.inspect(at: url) }
        }
    }

    @Test("Malformed and conflicting metadata never yields a partial successful result", arguments: [0, 1, 2, 3])
    func malformedXML(kind: Int) throws {
        let xml: String
        switch kind {
        case 0: xml = "<WIM><IMAGE INDEX=\"1\"><NAME>unfinished"
        case 1: xml = "<WIM><IMAGE INDEX=\"1\"><WINDOWS><ARCH>9</ARCH><ARCH>12</ARCH></WINDOWS></IMAGE></WIM>"
        case 2: xml = "<WIM><IMAGE INDEX=\"1\"><WINDOWS><ARCH>+9</ARCH></WINDOWS></IMAGE></WIM>"
        default: xml = "<WIM><IMAGE INDEX=\"1\"><WINDOWS><ARCH><OTHER/>9</ARCH></WINDOWS></IMAGE></WIM>"
        }
        try withFixture(xml: xml) { url in
            #expect(throws: WindowsWIMInspectionError.invalidXML) { try WindowsWIMInspector.inspect(at: url) }
        }
    }

    @Test("DTD and external entities are rejected before XML parsing")
    func externalEntities() throws {
        let xml = "<!DOCTYPE WIM [<!ENTITY secret SYSTEM 'file:///etc/passwd'>]><WIM><IMAGE INDEX=\"1\"><NAME>&secret;</NAME></IMAGE></WIM>"
        try withFixture(xml: xml) { url in
            #expect(throws: WindowsWIMInspectionError.unsafeXML) { try WindowsWIMInspector.inspect(at: url) }
        }
        try withFixture(xml: "<WIM><ESD><ENCRYPTED/></ESD>\(image(1))</WIM>") { url in
            #expect(throws: WindowsWIMInspectionError.unsafeXML) { try WindowsWIMInspector.inspect(at: url) }
        }
    }

    @Test("The declaration scan and XML parser consume the same strict UTF-16LE document",
          arguments: [0, 1, 2, 3, 4])
    func invalidEncodings(kind: Int) throws {
        let xml = kind == 1
            ? "<!DOCTYPE WIM [<!ENTITY expanded 'not allowed'>]><WIM><IMAGE INDEX=\"1\"><NAME>&expanded;</NAME></IMAGE></WIM>"
            : "<WIM>\(image(1))</WIM>"
        try withFixture(xml: xml, mutateXML: { bytes in
            switch kind {
            case 0, 1:
                bytes = Data(xml.utf8)
                if !bytes.count.isMultiple(of: 2) { bytes.append(0x20) }
            case 2:
                bytes = Data([0xFE, 0xFF])
                for unit in xml.utf16 {
                    bytes.append(UInt8(truncatingIfNeeded: unit >> 8))
                    bytes.append(UInt8(truncatingIfNeeded: unit))
                }
            case 3: bytes = Data([0xFF, 0xFE, 0, 0xD8])
            default: bytes = Data([0xFF, 0xFE, 0, 0xDC])
            }
        }) { url in
            #expect(throws: WindowsWIMInspectionError.invalidXML) { try WindowsWIMInspector.inspect(at: url) }
        }
    }

    @Test("UTF-16LE with and without its BOM retains supplementary Unicode", arguments: [true, false])
    func validUTF16LE(hasBOM: Bool) throws {
        let xml = "<?xml version=\"1.0\" encoding=\"UTF-16\"?><WIM>\(image(1, name: "Windows — 🪟"))</WIM>"
        try withFixture(xml: xml, mutateXML: { bytes in
            if !hasBOM { bytes.removeFirst(2) }
        }) { url in
            let result = try WindowsWIMInspector.inspect(at: url)
            #expect(result.entries.first?.name == "Windows — 🪟")
        }
    }

    @Test("Sparse multi-gigabyte containers inspect metadata at its 64-bit file offset")
    func sparseLargeImage() throws {
        try withFixture(xml: "<WIM>\(image(1))</WIM>") { url in
            let original = try Data(contentsOf: url)
            var header = Data(original.prefix(208))
            let metadata = Data(original.dropFirst(208))
            let offset: UInt64 = 8 * 1_024 * 1_024 * 1_024
            put(offset, at: 80, bytes: 8, in: &header)
            let writer = try FileHandle(forWritingTo: url)
            defer { try? writer.close() }
            try writer.truncate(atOffset: offset + UInt64(metadata.count))
            try writer.seek(toOffset: 0)
            try writer.write(contentsOf: header)
            try writer.seek(toOffset: offset)
            try writer.write(contentsOf: metadata)
            try writer.close()
            let result = try WindowsWIMInspector.inspect(at: url)
            #expect(result.entries.first?.build == 26300)
            #expect(result.entries.first?.architecture == .x86_64)
        }
    }

    @Test("Deep metadata and large individual strings remain bounded", arguments: [0, 1])
    func parsingLimits(kind: Int) throws {
        let xml = kind == 0
            ? "<WIM>" + String(repeating: "<OTHER>", count: 17) + String(repeating: "</OTHER>", count: 17) + "</WIM>"
            : "<WIM><IMAGE INDEX=\"1\"><NAME>" + String(repeating: "x", count: 16_385) + "</NAME></IMAGE></WIM>"
        try withFixture(xml: xml) { url in
            #expect(throws: WindowsWIMInspectionError.metadataLimitExceeded) { try WindowsWIMInspector.inspect(at: url) }
        }
    }

    @Test("Symbolic links, directories and short files are not accepted as image metadata")
    func unsafeFiles() throws {
        try withFixture(xml: "<WIM>\(image(1))</WIM>") { url in
            let alias = url.deletingLastPathComponent().appendingPathComponent("alias.wim")
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: url)
            #expect(throws: WindowsWIMInspectionError.unsafeFile) { try WindowsWIMInspector.inspect(at: alias) }
            #expect(throws: WindowsWIMInspectionError.unsafeFile) { try WindowsWIMInspector.inspect(at: url.deletingLastPathComponent()) }
            try Data([0]).write(to: url)
            #expect(throws: WindowsWIMInspectionError.invalidHeader) { try WindowsWIMInspector.inspect(at: url) }
        }
    }

    @Test("An owned read-only descriptor survives pathname replacement without changing the caller's position")
    func inspectOpenedDescriptor() throws {
        try withFixture(xml: "<WIM>\(image(1))</WIM>") { url in
            let expected = try WindowsWIMInspector.inspect(at: url)
            let bytes = try Data(contentsOf: url)
            let reader = try FileHandle(forReadingFrom: url)
            defer { try? reader.close() }
            try reader.seek(toOffset: 17)
            let moved = url.deletingLastPathComponent().appendingPathComponent("held-original.wim")
            try FileManager.default.moveItem(at: url, to: moved)
            try Data([0]).write(to: url)

            #expect(try WindowsWIMInspector.inspect(fileHandle: reader) == expected)
            #expect(try reader.offset() == 17)
            #expect(try reader.read(upToCount: 3) == Data(bytes[17..<20]))
            #expect(throws: WindowsWIMInspectionError.invalidHeader) { try WindowsWIMInspector.inspect(at: url) }
        }
    }

    @Test("Writable file handles are rejected without changing file contents", arguments: [true, false])
    func writableDescriptors(readWrite: Bool) throws {
        try withFixture(xml: "<WIM>\(image(1))</WIM>") { url in
            let expected = try Data(contentsOf: url)
            let writer: FileHandle
            if readWrite { writer = try FileHandle(forUpdating: url) }
            else { writer = try FileHandle(forWritingTo: url) }
            defer { try? writer.close() }
            #expect(throws: WindowsWIMInspectionError.writableDescriptor) {
                try WindowsWIMInspector.inspect(fileHandle: writer)
            }
            #expect(try Data(contentsOf: url) == expected)
        }
    }

    @Test("Already-open directory descriptors cannot stand in for a WIM file")
    func directoryDescriptor() throws {
        try withFixture(xml: "<WIM>\(image(1))</WIM>") { url in
            let descriptor = open(url.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
            try #require(descriptor >= 0)
            let directory = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            defer { try? directory.close() }
            #expect(throws: WindowsWIMInspectionError.unsafeFile) {
                try WindowsWIMInspector.inspect(fileHandle: directory)
            }
            #expect(fcntl(directory.fileDescriptor, F_GETFL) >= 0)
        }
    }

    private func image(_ index: Int, name: String = "Windows 11 Enterprise", architecture: UInt16 = 9,
                       edition: String = "Enterprise", type: String = "Client", build: UInt32 = 26300) -> String {
        """
        <IMAGE INDEX="\(index)"><NAME>\(name)</NAME><WINDOWS><ARCH>\(architecture)</ARCH>
        <EDITIONID>\(edition)</EDITIONID><INSTALLATIONTYPE>\(type)</INSTALLATIONTYPE>
        <LANGUAGES><LANGUAGE>en-US</LANGUAGE><DEFAULT>en-US</DEFAULT></LANGUAGES>
        <VERSION><MAJOR>10</MAJOR><MINOR>0</MINOR><BUILD>\(build)</BUILD><SPBUILD>9457</SPBUILD></VERSION>
        </WINDOWS></IMAGE>
        """
    }

    private func withFixture(xml: String, imageCount: Int = 1, bootIndex: Int = 0,
                             mutate: (inout Data) -> Void = { _ in },
                             mutateXML: (inout Data) -> Void = { _ in },
                             inspect: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("fixture.wim")
        var xmlBytes = Data([0xFF, 0xFE])
        xmlBytes.append(try #require(xml.data(using: .utf16LittleEndian)))
        mutateXML(&xmlBytes)
        var header = Data(repeating: 0, count: 208)
        header.replaceSubrange(0..<8, with: [0x4D, 0x53, 0x57, 0x49, 0x4D, 0, 0, 0])
        put(208, at: 8, bytes: 4, in: &header)
        put(0x10D00, at: 12, bytes: 4, in: &header)
        put(1, at: 40, bytes: 2, in: &header)
        put(1, at: 42, bytes: 2, in: &header)
        put(UInt64(imageCount), at: 44, bytes: 4, in: &header)
        put(UInt64(bootIndex), at: 120, bytes: 4, in: &header)
        put(UInt64(xmlBytes.count), at: 72, bytes: 7, in: &header)
        header[79] = 0x02
        put(208, at: 80, bytes: 8, in: &header)
        put(UInt64(xmlBytes.count), at: 88, bytes: 8, in: &header)
        mutate(&header)
        header.append(xmlBytes)
        try header.write(to: url)
        try inspect(url)
    }

    private func put(_ value: UInt64, at offset: Int, bytes: Int, in data: inout Data) {
        for index in 0..<bytes { data[offset + index] = UInt8(truncatingIfNeeded: value >> (index * 8)) }
    }
}
