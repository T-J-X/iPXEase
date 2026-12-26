import CryptoKit
import Foundation
import PXECore

/// Prepares an explicitly selected driver package in the WinPE RAM disk. The
/// package bytes are kept intact so Windows can enforce its catalog signature.
public enum WindowsDriverBootPreparation {
    /// Pinned wimboot accepts at most 31 bytes, excluding its NUL terminator.
    public static let maximumInjectedFilenameBytes = 31
    /// Conservatively retain 47 of wimboot's 63 virtual-file slots for Setup
    /// assets and the additional files the loader discovers in the WIM.
    public static let maximumInjectedDriverFiles = 16

    public static func injectedFilename(profileID: UUID, filename: String) -> String {
        var identity = Data(profileID.uuidString.lowercased().utf8)
        identity.append(0)
        identity.append(contentsOf: filename.utf8)
        let digest = SHA256.hash(data: identity).map { String(format: "%02x", $0) }.joined()
        return "ipxd-" + String(digest.prefix(24))
    }

    public static func wimBootFiles(
        imageID: UUID,
        profileID: UUID,
        manifest: WindowsDriverPayloadManifest
    ) throws -> [PXECore.WIMBootFile] {
        let aliases = try validatedAliases(profileID: profileID, manifest: manifest)
        return try zip(manifest.files, aliases).map { file, alias in
            try PXECore.WIMBootFile(
                source: PXECore.ManagedRelativePath(
                    "assets/\(imageID.uuidString)/drivers/\(profileID.uuidString)/\(file.filename)"
                ),
                destinationName: alias
            )
        }
    }

    public static func installScript(
        base: Data,
        profileID: UUID,
        manifest: WindowsDriverPayloadManifest
    ) throws -> Data {
        let aliases = try validatedAliases(profileID: profileID, manifest: manifest)
        guard let script = String(data: base, encoding: .utf8),
              !script.contains("\0"),
              script.components(separatedBy: "wpeinit\r\n").count == 2,
              script.components(separatedBy: "/installfrom %PXE_INSTALL_IMAGE%").count == 3 else {
            throw ServiceError.invalidConfiguration(
                "The Windows driver preparation script does not match the supported Setup handoff."
            )
        }
        let driverRoot = "X:\\IPXeaseDrivers\\\(profileID.uuidString)"
        var lines = [
            "set \"PXE_DRIVER_ROOT=\(driverRoot)\"",
            "if exist \"%PXE_DRIVER_ROOT%\" goto ipxease_driver_failed",
            "mkdir \"%PXE_DRIVER_ROOT%\"",
            "if errorlevel 1 goto ipxease_driver_failed",
        ]
        for (file, injected) in zip(manifest.files, aliases) {
            lines.append("if not exist \"%~dp0\(injected)\" goto ipxease_driver_failed")
            lines.append("copy /b \"%~dp0\(injected)\" \"%PXE_DRIVER_ROOT%\\\(file.filename)\" >nul")
            lines.append("if errorlevel 1 goto ipxease_driver_failed")
        }
        lines += [
            "drvload \"%PXE_DRIVER_ROOT%\\\(manifest.infFilename)\" >\"%PXE_DRIVER_ROOT%\\drvload.log\" 2>&1",
            "if errorlevel 1 goto ipxease_driver_failed",
            "echo IPXease loaded the selected driver into Windows PE; Setup will also receive this package.",
            "goto ipxease_driver_ready",
            ":ipxease_driver_failed",
            "echo IPXease could not prepare or load the selected Windows driver. Setup has not started.",
            "if exist \"%PXE_DRIVER_ROOT%\\drvload.log\" type \"%PXE_DRIVER_ROOT%\\drvload.log\"",
            "pause",
            "wpeutil reboot",
            "exit /b 6",
            ":ipxease_driver_ready",
        ]
        let prepared = script.replacingOccurrences(
            of: "wpeinit\r\n",
            with: "wpeinit\r\n" + lines.joined(separator: "\r\n") + "\r\n"
        ).replacingOccurrences(
            of: "/installfrom %PXE_INSTALL_IMAGE%",
            with: "/installfrom %PXE_INSTALL_IMAGE% /InstallDrivers \"\(driverRoot)\""
        )
        return Data(prepared.utf8)
    }

    private static func validatedAliases(
        profileID: UUID,
        manifest: WindowsDriverPayloadManifest
    ) throws -> [String] {
        let names = manifest.files.map(\.filename)
        let aliases = names.map { injectedFilename(profileID: profileID, filename: $0) }
        guard !names.isEmpty, names.count <= maximumInjectedDriverFiles,
              names.contains(manifest.infFilename), safeFilename(manifest.infFilename),
              names.allSatisfy(safeFilename),
              Set(names.map { $0.lowercased() }).count == names.count,
              Set(aliases).count == aliases.count,
              aliases.allSatisfy({ $0.utf8.count <= maximumInjectedFilenameBytes && safeFilename($0) }) else {
            throw ServiceError.invalidConfiguration(
                "The selected Windows driver files exceed the boot loader's limits or do not have unique, safe names."
            )
        }
        return aliases
    }

    private static func safeFilename(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 120
            && name != "." && name != ".."
            && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-._".contains($0)) }
    }
}
