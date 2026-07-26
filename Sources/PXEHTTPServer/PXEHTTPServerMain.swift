import Darwin
import Foundation
import PXEServiceKit

@main
struct PXEHTTPServerMain {
    static func main() async {
        do {
            let options = try parse(Array(CommandLine.arguments.dropFirst()))
            guard options.serve else {
                print(usage)
                return
            }
            try dropPrivilegesIfRequested(userID: options.userID, groupID: options.groupID)
            let server = try PXEHTTPServer(configuration: HTTPServerConfiguration(
                host: options.host,
                port: options.port,
                contentRoot: options.root,
                maximumConnections: options.maximumConnections
            ))
            try await server.start()
            print("PXE Studio HTTP server listening on \(options.host):\(options.port)")
            await waitForTerminationSignal()
            try await server.stop()
        } catch {
            FileHandle.standardError.write(Data("PXEHTTPServer: \(error.localizedDescription)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    private struct Options {
        var serve = false
        var host = "0.0.0.0"
        var port = 8080
        var root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        var maximumConnections = 64
        var userID: uid_t?
        var groupID: gid_t?
    }

    private static func parse(_ arguments: [String]) throws -> Options {
        var options = Options()
        var index = 0
        while index < arguments.count {
            switch arguments[index] {
            case "--serve": options.serve = true
            case "--host":
                index += 1; guard index < arguments.count else { throw ServiceError.invalidConfiguration("--host requires a value") }
                options.host = arguments[index]
            case "--port":
                index += 1; guard index < arguments.count, let value = Int(arguments[index]) else { throw ServiceError.invalidConfiguration("--port requires an integer") }
                options.port = value
            case "--root":
                index += 1; guard index < arguments.count else { throw ServiceError.invalidConfiguration("--root requires a value") }
                options.root = URL(fileURLWithPath: arguments[index], isDirectory: true)
            case "--max-connections":
                index += 1; guard index < arguments.count, let value = Int(arguments[index]) else { throw ServiceError.invalidConfiguration("--max-connections requires an integer") }
                options.maximumConnections = value
            case "--run-as-user":
                index += 1; guard index < arguments.count, let value = uid_t(arguments[index]), value > 0 else { throw ServiceError.invalidConfiguration("--run-as-user requires a non-root numeric UID") }
                options.userID = value
            case "--run-as-group":
                index += 1; guard index < arguments.count, let value = gid_t(arguments[index]), value > 0 else { throw ServiceError.invalidConfiguration("--run-as-group requires a non-root numeric GID") }
                options.groupID = value
            case "--help", "-h": return options
            default: throw ServiceError.invalidConfiguration("Unknown argument: \(arguments[index])")
            }
            index += 1
        }
        return options
    }

    private static var usage: String {
        """
        Usage: PXEHTTPServer --serve --root PATH [--host NUMERIC_IP] [--port PORT] [--max-connections COUNT]
                             [--run-as-user UID --run-as-group GID]

        The server stays inert unless --serve is supplied.
        """
    }

    private static func dropPrivilegesIfRequested(userID: uid_t?, groupID: gid_t?) throws {
        guard userID != nil || groupID != nil else { return }
        guard let userID, let groupID else {
            throw ServiceError.invalidConfiguration("Both --run-as-user and --run-as-group are required.")
        }
        guard userID > 0, groupID > 0 else {
            throw ServiceError.invalidConfiguration("The HTTP server may not retain root credentials.")
        }
        if geteuid() == 0 {
            guard setgroups(0, nil) == 0, setgid(groupID) == 0, setuid(userID) == 0 else {
                throw ServiceError.invalidConfiguration("The HTTP server could not drop privileges: errno \(errno).")
            }
        }
        guard geteuid() == userID, getegid() == groupID else {
            throw ServiceError.invalidConfiguration("The HTTP server is not running with the requested credentials.")
        }
    }

    private static func waitForTerminationSignal() async {
        signal(SIGINT, SIG_IGN)
        signal(SIGTERM, SIG_IGN)
        await withCheckedContinuation { continuation in
            let intSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
            let termSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global())
            let lock = NSLock()
            var resumed = false
            let handler = {
                lock.withLock {
                    guard !resumed else { return }
                    resumed = true
                    intSource.cancel()
                    termSource.cancel()
                    continuation.resume()
                }
            }
            intSource.setEventHandler(handler: handler)
            termSource.setEventHandler(handler: handler)
            intSource.resume()
            termSource.resume()
        }
    }
}
