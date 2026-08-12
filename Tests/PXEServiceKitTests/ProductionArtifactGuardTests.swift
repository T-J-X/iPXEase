import Foundation
import Testing

@Suite("Production artifact fixture guard", .serialized)
struct ProductionArtifactGuardTests {
    @Test("scanner accepts clean app executable and rejects a fixture marker")
    func scannerBehavior() throws {
        let scanner = try #require(
            fixtureBundle
                .url(forResource: "verify-production-app-content", withExtension: "sh")
        )
        let temporaryRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-artifact-guard-\(UUID().uuidString)", isDirectory: true)
        let app = temporaryRoot.appendingPathComponent("PXE Studio.app", isDirectory: true)
        let executable = app.appendingPathComponent("Contents/MacOS/PXE Studio")
        defer { try? FileManager.default.removeItem(at: temporaryRoot) }

        try FileManager.default.createDirectory(
            at: executable.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("clean production executable".utf8).write(to: executable)

        let cleanResult = try run(scanner: scanner, app: app)
        #expect(cleanResult.status == 0)
        #expect(cleanResult.output.contains("fixture guard passed"))

        try Data("binary PXE_STUDIO_DEMO_MODE marker".utf8).write(to: executable)
        let fixtureResult = try run(scanner: scanner, app: app)
        #expect(fixtureResult.status == 1)
    }

    private func run(scanner: URL, app: URL) throws -> (status: Int32, output: String) {
        let process = Process()
        let standardOutput = Pipe()
        let standardError = Pipe()
        let output = LockedOutput()
        let outputDrain = DispatchGroup()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-f", scanner.path, app.path]
        process.standardOutput = standardOutput
        process.standardError = standardError
        try process.run()

        outputDrain.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let data = standardOutput.fileHandleForReading.readDataToEndOfFile()
            output.append(data)
            outputDrain.leave()
        }
        outputDrain.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let data = standardError.fileHandleForReading.readDataToEndOfFile()
            output.append(data)
            outputDrain.leave()
        }

        let deadline = DispatchTime.now() + .seconds(5)
        while process.isRunning && DispatchTime.now() < deadline {
            usleep(10_000)
        }

        if process.isRunning {
            process.terminate()
            _ = outputDrain.wait(timeout: .now() + .seconds(1))
            throw ScannerError.timeout
        }

        _ = outputDrain.wait(timeout: .now() + .seconds(1))
        return (process.terminationStatus, String(decoding: output.snapshot(), as: UTF8.self))
    }

    private enum ScannerError: Error {
        case timeout
    }

    private final class BundleAnchor: NSObject {}

    private final class LockedOutput: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()

        func append(_ bytes: Data) {
            lock.lock()
            data.append(bytes)
            lock.unlock()
        }

        func snapshot() -> Data {
            lock.lock()
            defer { lock.unlock() }
            return data
        }
    }

    private var fixtureBundle: Bundle {
#if SWIFT_PACKAGE
        Bundle.module
#else
        Bundle(for: BundleAnchor.self)
#endif
    }
}
