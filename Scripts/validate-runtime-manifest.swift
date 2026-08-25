#!/usr/bin/env swift

import CryptoKit
import Foundation

struct ManifestValidationError: Error, CustomStringConvertible {
    let description: String
}

struct Options {
    let root: URL
    let updateMutableHashes: Bool
}

struct ValidationResult {
    var checkedFiles = 0
}

func parseOptions() throws -> Options {
    var root: URL?
    var updateMutableHashes = false
    var arguments = Array(CommandLine.arguments.dropFirst())
    while !arguments.isEmpty {
        switch arguments.removeFirst() {
        case "--root":
            guard let rootValue = arguments.first else {
                throw ManifestValidationError(description: "--root requires a directory")
            }
            arguments.removeFirst()
            root = URL(fileURLWithPath: rootValue, isDirectory: true).standardizedFileURL
        case "--update":
            updateMutableHashes = true
        case "--check":
            break
        case "--help", "-h":
            print("usage: validate-runtime-manifest.swift [--check|--update] --root <ThirdParty directory>")
            exit(0)
        case let argument:
            throw ManifestValidationError(description: "unknown argument: \(argument)")
        }
    }
    guard let root else {
        throw ManifestValidationError(description: "--root is required")
    }
    return Options(root: root, updateMutableHashes: updateMutableHashes)
}

func safeRelativeURL(_ value: String, under root: URL) throws -> URL {
    guard !value.isEmpty,
          !value.hasPrefix("/"),
          !value.contains("\\"),
          !value.split(separator: "/").contains("..") else {
        throw ManifestValidationError(description: "unsafe manifest path: \(value)")
    }
    return root.appendingPathComponent(value, isDirectory: false).standardizedFileURL
}

func sha256(of url: URL) throws -> String {
    let data: Data
    do {
        data = try Data(contentsOf: url, options: [.mappedIfSafe])
    } catch {
        throw ManifestValidationError(description: "cannot read \(url.path): \(error.localizedDescription)")
    }
    return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

func validateFile(
    path: String,
    expected: String,
    root: URL,
    result: inout ValidationResult
) throws {
    guard expected.count == 64,
          expected.allSatisfy({ $0.isHexDigit && !$0.isUppercase }) else {
        throw ManifestValidationError(description: "invalid SHA-256 for \(path)")
    }
    let url = try safeRelativeURL(path, under: root)
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
        throw ManifestValidationError(description: "manifest file is missing: \(path)")
    }
    let actual = try sha256(of: url)
    guard actual == expected else {
        throw ManifestValidationError(
            description: "manifest hash mismatch for \(path) (expected \(expected), received \(actual))"
        )
    }
    result.checkedFiles += 1
}

func validateAndMaybeUpdate(
    _ node: Any,
    root: URL,
    updateMutableHashes: Bool,
    result: inout ValidationResult
) throws -> Any {
    if var dictionary = node as? [String: Any] {
        if let path = dictionary["path"] as? String,
           let expected = dictionary["sha256"] as? String {
            try validateFile(path: path, expected: expected, root: root, result: &result)
        }

        if let path = dictionary["binaryPath"] as? String {
            if let expected = dictionary["binarySHA256"] as? String {
                let url = try safeRelativeURL(path, under: root)
                let actual = try sha256(of: url)
                if updateMutableHashes {
                    dictionary["binarySHA256"] = actual
                    result.checkedFiles += 1
                } else {
                    try validateFile(path: path, expected: expected, root: root, result: &result)
                }
            } else if let expected = dictionary["releaseSHA256"] as? String {
                try validateFile(path: path, expected: expected, root: root, result: &result)
            }
        }

        for key in dictionary.keys {
            guard let child = dictionary[key] else { continue }
            dictionary[key] = try validateAndMaybeUpdate(
                child,
                root: root,
                updateMutableHashes: updateMutableHashes,
                result: &result
            )
        }
        return dictionary
    }

    if let array = node as? [Any] {
        return try array.map {
            try validateAndMaybeUpdate(
                $0,
                root: root,
                updateMutableHashes: updateMutableHashes,
                result: &result
            )
        }
    }
    return node
}

func validateSecureBootBindings(_ manifest: [String: Any]) throws {
    guard let components = manifest["components"] as? [String: Any],
          let ipxe = components["ipxe"] as? [String: Any],
          let artifacts = ipxe["artifacts"] as? [String: Any],
          let secureBoot = components["secureBoot"] as? [String: Any] else {
        throw ManifestValidationError(description: "manifest is missing the component graph")
    }

    for stageName in ["firstStage", "secondStage", "wimboot"] {
        guard let stage = secureBoot[stageName] as? [String: Any],
              let artifactKey = stage["artifactKey"] as? String,
              let fileSHA256 = stage["fileSHA256"] as? String else {
            throw ManifestValidationError(description: "secure-boot binding is inconsistent for \(stageName)")
        }
        let artifactSHA256: String?
        if artifactKey == "wimboot" {
            artifactSHA256 = (components["wimboot"] as? [String: Any])?["releaseSHA256"] as? String
        } else {
            artifactSHA256 = (artifacts[artifactKey] as? [String: Any])?["sha256"] as? String
        }
        guard fileSHA256 == artifactSHA256 else {
            throw ManifestValidationError(description: "secure-boot binding is inconsistent for \(stageName)")
        }
    }
}

func run() throws {
    let options = try parseOptions()
    let manifestURL = options.root.appendingPathComponent("manifest.json")
    let input = try Data(contentsOf: manifestURL)
    guard var manifest = try JSONSerialization.jsonObject(with: input) as? [String: Any],
          let schemaVersion = manifest["schemaVersion"] as? Int,
          schemaVersion == 2 else {
        throw ManifestValidationError(description: "manifest schemaVersion must be 2")
    }

    try validateSecureBootBindings(manifest)
    var result = ValidationResult()
    manifest = try validateAndMaybeUpdate(
        manifest,
        root: options.root,
        updateMutableHashes: options.updateMutableHashes,
        result: &result
    ) as! [String: Any]

    if options.updateMutableHashes {
        var output = try JSONSerialization.data(
            withJSONObject: manifest,
            options: [.prettyPrinted, .sortedKeys]
        )
        output.append(0x0A)
        try output.write(to: manifestURL, options: .atomic)
        print("runtime-manifest: UPDATED \(result.checkedFiles) files at \(manifestURL.path)")
    } else {
        print("runtime-manifest: PASS checked=\(result.checkedFiles) root=\(options.root.path)")
    }
}

do {
    try run()
} catch {
    fputs("runtime-manifest: FAIL \(error)\n", stderr)
    exit(1)
}
