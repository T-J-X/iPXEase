#!/usr/bin/env swift

import CryptoKit
import Foundation

struct ManifestValidationError: Error, CustomStringConvertible {
    let description: String
}

struct Options {
    let root: URL
    let updateWinPE: Bool
}

func parseOptions() throws -> Options {
    var root: URL?
    var updateWinPE: Bool?
    var arguments = Array(CommandLine.arguments.dropFirst())
    while !arguments.isEmpty {
        let argument = arguments.removeFirst()
        switch argument {
        case "--root":
            guard root == nil, let rootValue = arguments.first, !rootValue.isEmpty else {
                throw ManifestValidationError(description: "--root requires one directory")
            }
            arguments.removeFirst()
            root = URL(fileURLWithPath: rootValue, isDirectory: true).standardizedFileURL
        case "--update", "--check":
            guard updateWinPE == nil else {
                throw ManifestValidationError(description: "choose --check or --update once")
            }
            updateWinPE = argument == "--update"
        case "--help", "-h":
            print("usage: validate-runtime-manifest.swift [--check|--update] --root <ThirdParty directory>")
            print("--update refreshes only the WinPE bootstrap digest after checking the other inputs.")
            exit(0)
        default:
            throw ManifestValidationError(description: "unknown argument: \(argument)")
        }
    }
    guard let root else {
        throw ManifestValidationError(description: "--root is required")
    }
    return Options(root: root, updateWinPE: updateWinPE ?? false)
}

// Only fixed schema paths reach this function. Open each component relative
// to the previously verified directory, including the manifest itself.
func readFile(_ path: String, under root: Int32) throws -> Data {
    var opened = [Int32]()
    defer { for fd in opened { close(fd) } }
    let parts = path.split(separator: "/")
    for (index, part) in parts.enumerated() {
        let kind = index == parts.count - 1 ? O_NONBLOCK : O_DIRECTORY
        let fd = openat(opened.last ?? root, String(part), O_RDONLY | O_CLOEXEC | O_NOFOLLOW | kind)
        guard fd >= 0 else {
            throw ManifestValidationError(description: "missing, unreadable or symbolic runtime path: \(path)")
        }
        opened.append(fd)
    }
    var metadata = stat()
    guard let fd = opened.last, fstat(fd, &metadata) == 0,
          metadata.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else {
        throw ManifestValidationError(description: "expected a regular runtime file: \(path)")
    }
    return try FileHandle(fileDescriptor: fd, closeOnDealloc: false).readToEnd() ?? Data()
}

// JSONSerialization can bridge true and 1.0 to Int(1).
func integer(_ value: Any?, equals expected: Int) -> Bool {
    guard let number = value as? NSNumber,
          ["i", "s", "l", "q", "I", "S", "L", "Q"].contains(String(cString: number.objCType)) else {
        return false
    }
    return number == NSNumber(value: expected)
}

// JSONSerialization keeps only one value per key. Compare the number of
// member separators before and after parsing to reject ambiguous manifests.
// Ignore punctuation inside strings, including escaped quotes and backslashes.
// Foundation also accepts trailing commas that the packaging verifier rejects.
func fieldCount(_ json: Data) throws -> Int {
    var count = 0
    var quoted = false
    var escaped = false
    var afterComma = false
    for byte in json {
        if quoted {
            if escaped {
                escaped = false
            } else if byte == UInt8(ascii: "\\") {
                escaped = true
            } else if byte == UInt8(ascii: "\"") {
                quoted = false
            }
            continue
        }
        switch byte {
        case 0x09, 0x0A, 0x0D, 0x20: continue
        case UInt8(ascii: "\""): quoted = true
        case UInt8(ascii: ":"): count += 1
        case UInt8(ascii: "]"), UInt8(ascii: "}"):
            guard !afterComma else {
                throw ManifestValidationError(description: "trailing comma in runtime manifest")
            }
        default: break
        }
        afterComma = byte == UInt8(ascii: ",")
    }
    return count
}

func validatePayloads(
    _ manifest: inout [String: Any],
    root: Int32,
    updateWinPE: Bool
) throws -> Int {
    guard var components = manifest["components"] as? [String: Any],
          let ipxe = components["ipxe"] as? [String: Any],
          let artifacts = ipxe["artifacts"] as? [String: Any],
          let secureBoot = components["secureBoot"] as? [String: Any],
          secureBoot["activationState"] as? String == "actionRequired" else {
        throw ManifestValidationError(description: "missing component graph or invalid Secure Boot activation state")
    }
    guard var winPE = components["windowsSMBCredentialBootstrap"] as? [String: Any],
          winPE["version"] as? String == "0.1.0",
          winPE["architecture"] as? String == "x86_64",
          integer(winPE["protocolVersion"], equals: 1) else {
        throw ManifestValidationError(description: "missing or unsupported Windows SMB credential bootstrap")
    }

    var checked = 0
    func verify(_ entry: Any?, _ path: String, pin: String = "sha256", refresh: Bool = false) throws -> String {
        let pathKey = pin == "sha256" ? "path" : "binaryPath"
        guard let record = entry as? [String: Any], record[pathKey] as? String == path,
              let expected = record[pin] as? String, expected.utf8.count == 64,
              expected.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw ManifestValidationError(description: "missing or invalid manifest entry for \(path)")
        }
        let data = try readFile(path, under: root)
        let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard refresh || actual == expected else {
            throw ManifestValidationError(description: "manifest hash mismatch for \(path) (expected \(expected), received \(actual))")
        }
        checked += 1
        return actual
    }

    // The signed app has its own dnsmasq pin. It must always match, including
    // when a source rebuild requests a new WinPE bootstrap digest.
    _ = try verify(components["dnsmasq"], "dnsmasq", pin: "binarySHA256")
    var hashes = ["wimboot": try verify(components["wimboot"], "wimboot", pin: "releaseSHA256")]
    let roles = [
        ("bios", "ipxeboot/x86_64/undionly.kpxe"),
        ("uefiSNP", "ipxeboot/x86_64/snponly.efi"),
        ("uefiFull", "ipxeboot/x86_64/ipxe.efi"),
        ("secureBootShim", "ipxeboot/x86_64-sb/shimx64.efi"),
        ("secureBootSNP", "ipxeboot/x86_64-sb/snponly.efi"),
        ("secureBootFull", "ipxeboot/x86_64-sb/ipxe.efi"),
    ]
    guard Set(components.keys) == ["dnsmasq", "ipxe", "secureBoot", "wimboot", "windowsSMBCredentialBootstrap"],
          Set(artifacts.keys) == Set(roles.map { $0.0 }) else {
        throw ManifestValidationError(description: "unexpected runtime component or iPXE role")
    }
    for (role, path) in roles {
        hashes[role] = try verify(artifacts[role], path)
    }
    for (stageName, role) in [("firstStage", "secureBootShim"), ("secondStage", "secureBootSNP"), ("wimboot", "wimboot")] {
        guard let stage = secureBoot[stageName] as? [String: Any],
              stage["artifactKey"] as? String == role,
              let digest = stage["fileSHA256"] as? String, digest == hashes[role] else {
            throw ManifestValidationError(description: "secure-boot binding is inconsistent for \(stageName)")
        }
    }

    let digest = try verify(winPE, "winpe/pxease-winpe-bootstrap.exe", pin: "binarySHA256", refresh: updateWinPE)
    if updateWinPE {
        winPE["binarySHA256"] = digest
        components["windowsSMBCredentialBootstrap"] = winPE
        manifest["components"] = components
    }
    return checked
}

func run() throws {
    let options = try parseOptions()
    let root = open(options.root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard root >= 0 else {
        throw ManifestValidationError(description: "missing, unreadable or symbolic runtime directory: \(options.root.path)")
    }
    defer { close(root) }
    let input = try readFile("manifest.json", under: root)
    guard !input.contains(0), !input.starts(with: [0xEF, 0xBB, 0xBF]) else {
        throw ManifestValidationError(description: "expected UTF-8 manifest without a byte order mark")
    }
    guard var manifest = try JSONSerialization.jsonObject(with: input) as? [String: Any],
          integer(manifest["schemaVersion"], equals: 2) else {
        throw ManifestValidationError(description: "manifest schemaVersion must be 2")
    }
    guard try fieldCount(input) == fieldCount(JSONSerialization.data(withJSONObject: manifest)) else {
        throw ManifestValidationError(description: "duplicate fields or invalid manifest encoding")
    }
    let checked = try validatePayloads(&manifest, root: root, updateWinPE: options.updateWinPE)
    if options.updateWinPE {
        let manifestURL = options.root.appendingPathComponent("manifest.json")
        var output = try JSONSerialization.data(
            withJSONObject: manifest,
            options: [.prettyPrinted, .sortedKeys]
        )
        output.append(0x0A)
        try output.write(to: manifestURL, options: .atomic)
        print("runtime-manifest: UPDATED WinPE bootstrap checked=\(checked) at \(manifestURL.path)")
    } else {
        print("runtime-manifest: PASS checked=\(checked) root=\(options.root.path)")
    }
}

do {
    try run()
} catch {
    FileHandle.standardError.write(Data("runtime-manifest: FAIL \(error)\n".utf8))
    exit(1)
}
