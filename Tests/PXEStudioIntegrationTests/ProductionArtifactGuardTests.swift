import Foundation
import Testing

@Suite("Production artifact fixture guard", .serialized)
struct ProductionArtifactGuardTests {
    @Test("scanner accepts clean app executable and rejects a fixture marker")
    func scannerBehavior() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let scanner = repositoryRoot.appendingPathComponent("Scripts/verify-production-app-content.sh")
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
        #expect(fixtureResult.status != 0)
        #expect(fixtureResult.output.contains("shipping fixture marker found"))
    }

    private func run(scanner: URL, app: URL) throws -> (status: Int32, output: String) {
        let process = Process()
        let output = Pipe()
        process.executableURL = scanner
        process.arguments = [app.path]
        process.standardOutput = output
        process.standardError = output
        try process.run()
        process.waitUntilExit()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}
