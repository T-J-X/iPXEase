import Foundation
import Testing

@Suite("Gemma MIL broadcast hardening", .serialized)
struct GemmaMILBroadcastHardeningTests {
    private struct CommandResult {
        let status: Int32
        let standardOutput: String
        let standardError: String
    }

    private var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private var hardenerURL: URL {
        repositoryRoot.appendingPathComponent(
            "Scripts/gemma-mil-broadcast-hardening.py"
        )
    }

    @Test("repairs only the Core ML 8.2 negative-one expand sentinel")
    func repairsVerifiedPattern() throws {
        let fixture = try makeFixture(contents: Self.singleUnsafeProgram)
        defer { try? FileManager.default.removeItem(at: fixture.deletingLastPathComponent()) }

        let result = try run(arguments: [fixture.path])
        #expect(result.status == 0, Comment(rawValue: result.standardError))
        #expect(result.standardOutput.contains("repaired=1 tile-consumers=2"))

        let repaired = try String(contentsOf: fixture, encoding: .utf8)
        #expect(repaired.contains("values = (one, one, sequence, sequence)"))
        #expect(repaired.contains("axis = const"))
        #expect(repaired.contains("val = tensor<int32, []>(-1)"))

        let check = try run(arguments: ["--check", fixture.path])
        #expect(check.status == 0, Comment(rawValue: check.standardError))
        #expect(check.standardOutput.contains("unsafe-broadcasts=0"))
    }

    @Test("fails closed when the expected converter defect is absent")
    func rejectsAbsentPattern() throws {
        let safeProgram = Self.singleUnsafeProgram.replacingOccurrences(
            of: "values = (one, axis, sequence, sequence)",
            with: "values = (one, one, sequence, sequence)"
        )
        let fixture = try makeFixture(contents: safeProgram)
        defer { try? FileManager.default.removeItem(at: fixture.deletingLastPathComponent()) }

        let before = try Data(contentsOf: fixture)
        let result = try run(arguments: [fixture.path])
        #expect(result.status != 0)
        #expect(result.standardError.contains("expected exactly one unsafe broadcast"))
        #expect(try Data(contentsOf: fixture) == before)
    }

    @Test("fails closed rather than guessing when multiple broadcasts match")
    func rejectsMultiplePatterns() throws {
        let second = Self.singleUnsafeProgram
            .replacingOccurrences(of: "target", with: "target_two")
            .replacingOccurrences(of: "repetitions", with: "repetitions_two")
            .replacingOccurrences(of: "mask", with: "mask_two")
        let fixture = try makeFixture(contents: Self.singleUnsafeProgram + "\n" + second)
        defer { try? FileManager.default.removeItem(at: fixture.deletingLastPathComponent()) }

        let before = try Data(contentsOf: fixture)
        let result = try run(arguments: [fixture.path])
        #expect(result.status != 0)
        #expect(result.standardError.contains("expected exactly one unsafe broadcast"))
        #expect(try Data(contentsOf: fixture) == before)
    }

    @Test("check mode rejects an unrepaired payload without mutating it")
    func checkRejectsUnsafePayload() throws {
        let fixture = try makeFixture(contents: Self.singleUnsafeProgram)
        defer { try? FileManager.default.removeItem(at: fixture.deletingLastPathComponent()) }

        let before = try Data(contentsOf: fixture)
        let result = try run(arguments: ["--check", fixture.path])
        #expect(result.status != 0)
        #expect(result.standardError.contains("unsafe-broadcasts=1"))
        #expect(try Data(contentsOf: fixture) == before)
    }

    @Test("converter hardens before prediction and has no runbook-only hash dependency")
    func converterContract() throws {
        let converter = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "Scripts/gemma-coreml-converter.py"
            ),
            encoding: .utf8
        )
        let launcher = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "Scripts/convert-gemma-classifier.sh"
            ),
            encoding: .utf8
        )
        let hardening = try #require(
            converter.range(of: "Hardening the Core ML 8.2 dynamic-expand broadcast")
        )
        let firstTokenProbe = try #require(
            converter.range(of: "Running compiled first-token qualification probe")
        )
        let manifestHash = try #require(
            converter.range(of: "model_tree_digest = sha256_bytes(canonical_tree_manifest")
        )

        #expect(hardening.lowerBound < firstTokenProbe.lowerBound)
        #expect(firstTokenProbe.lowerBound < manifestHash.lowerBound)
        #expect(converter.contains("milBroadcastHardening"))
        #expect(converter.contains("def canonical_tree_manifest"))
        #expect(!converter.contains("QWEN_DEEPSEEK_R0_RUNBOOK"))
        #expect(launcher.contains("Scripts/gemma-mil-broadcast-hardening.py"))
        #expect(!launcher.contains("QWEN_DEEPSEEK_R0_RUNBOOK"))
    }

    @Test("manifest check binds the corrected payload to the exact hardener")
    func manifestBindsHardener() throws {
        let fixture = try makeFixture(contents: Self.singleUnsafeProgram)
        defer { try? FileManager.default.removeItem(at: fixture.deletingLastPathComponent()) }
        let repair = try run(arguments: [fixture.path])
        #expect(repair.status == 0, Comment(rawValue: repair.standardError))

        let scriptDigest = try SHA256Digest.file(at: hardenerURL)
        let manifest = fixture.deletingLastPathComponent().appendingPathComponent("manifest.json")
        let manifestText = #"""
            {
              "provenance": {
                "conversion": {
                  "milBroadcastHardening": {
                    "revision": "negative-one-expand-sentinel-v1",
                    "scriptSHA256": "\#(scriptDigest)"
                  }
                }
              }
            }
            """#
        try Data(manifestText.utf8).write(to: manifest, options: .atomic)

        let check = try run(arguments: [
            "--check", "--manifest", manifest.path, fixture.path,
        ])
        #expect(check.status == 0, Comment(rawValue: check.standardError))
        #expect(check.standardOutput.contains("manifest-hardening=negative-one-expand-sentinel-v1"))
    }

    private func makeFixture(contents: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-gemma-mil-hardening-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fixture = directory.appendingPathComponent("model.mil")
        try Data(contents.utf8).write(to: fixture, options: .atomic)
        return fixture
    }

    private func run(arguments: [String]) throws -> CommandResult {
        _ = try #require(
            FileManager.default.fileExists(atPath: hardenerURL.path),
            "The Gemma MIL hardening script is missing"
        )
        let process = Process()
        let output = Pipe()
        let error = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = [hardenerURL.path] + arguments
        process.currentDirectoryURL = repositoryRoot
        process.standardOutput = output
        process.standardError = error
        try process.run()
        process.waitUntilExit()
        return CommandResult(
            status: process.terminationStatus,
            standardOutput: String(
                decoding: output.fileHandleForReading.readDataToEndOfFile(),
                as: UTF8.self
            ),
            standardError: String(
                decoding: error.fileHandleForReading.readDataToEndOfFile(),
                as: UTF8.self
            )
        )
    }

    private static let singleUnsafeProgram = #"""
        tensor<int32, []> axis = const()[name = tensor<string, []>("axis"), val = tensor<int32, []>(-1)];
        tensor<int32, []> one = const()[name = tensor<string, []>("one"), val = tensor<int32, []>(1)];
        tensor<int32, []> sequence = const()[name = tensor<string, []>("sequence"), val = tensor<int32, []>(2)];
        tensor<int32, [4]> target = concat(axis = axis, interleave = false, values = (one, axis, sequence, sequence))[name = tensor<string, []>("target")];
        tensor<int32, [4]> repetitions = real_div(x = target, y = source_shape)[name = tensor<string, []>("repetitions")];
        tensor<bool, [?, ?, ?, ?]> mask = tile(reps = repetitions, x = source_mask)[name = tensor<string, []>("mask")];
        tensor<int32, [4]> repetitions_b = real_div(x = target, y = source_shape_b)[name = tensor<string, []>("repetitions_b")];
        tensor<bool, [?, ?, ?, ?]> mask_b = tile(reps = repetitions_b, x = source_mask_b)[name = tensor<string, []>("mask_b")];
        """#
}

private enum SHA256Digest {
    static func file(at url: URL) throws -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shasum")
        process.arguments = ["-a", "256", url.path]
        process.standardOutput = output
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw CocoaError(.fileReadUnknown)
        }
        return String(
            decoding: output.fileHandleForReading.readDataToEndOfFile(),
            as: UTF8.self
        ).split(separator: " ", maxSplits: 1).first.map(String.init) ?? ""
    }
}
