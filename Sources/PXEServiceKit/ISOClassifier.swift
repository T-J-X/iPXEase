import Darwin
import Foundation
import PXECore

public protocol ISOClassifying: Sendable {
    func classify(sourceFilename: String, mountedAt root: URL?) async throws -> ISOClassification
}

/// Reads only the bounded ISO header region needed to report partition-table
/// facts. It deliberately does not inspect or copy the ISO payload and never
/// turns a detected layout into a firmware or Secure Boot claim.
public enum ISOPartitionLayoutInspector {
    public static let maximumHeaderBytes = 128 * 1_024

    public static func inspect(fileURL: URL) throws -> ISOPartitionLayout {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        return classify(try handle.read(upToCount: maximumHeaderBytes) ?? Data())
    }

    public static func classify(_ data: Data) -> ISOPartitionLayout {
        let hasMBR = hasMasterBootRecord(in: data)
        let hasGPT = hasGUIDPartitionTable(in: data)
        switch (hasGPT, hasMBR) {
        case (true, true): return .hybrid
        case (true, false): return .gpt
        case (false, true): return .mbr
        case (false, false): return .unknown
        }
    }

    private static func hasMasterBootRecord(in data: Data) -> Bool {
        guard data.count >= 512,
              data[510] == 0x55,
              data[511] == 0xAA else {
            return false
        }
        // A signature alone also occurs in non-partitioned boot records. Count
        // a table only when at least one entry carries a type and extent.
        for index in 0..<4 {
            let offset = 446 + index * 16
            guard offset + 16 <= data.count else { return false }
            let type = data[offset + 4]
            let firstLBA = littleEndianUInt32(data, offset: offset + 8)
            let sectorCount = littleEndianUInt32(data, offset: offset + 12)
            if type != 0, firstLBA != 0, sectorCount != 0 { return true }
        }
        return false
    }

    private static func hasGUIDPartitionTable(in data: Data) -> Bool {
        guard data.count >= 8 else { return false }
        let signature = Array("EFI PART".utf8)
        // Hybrid ISO layouts conventionally place the GPT header at LBA 1,
        // but checking bounded 512-byte offsets also handles 2048-byte ISO
        // sector variants without scanning the image payload.
        for offset in stride(from: 512, to: data.count - 7, by: 512) {
            guard Array(data[offset..<(offset + 8)]) == signature else { continue }
            let headerSize = littleEndianUInt32(data, offset: offset + 12)
            let currentLBA = littleEndianUInt64(data, offset: offset + 24)
            guard (92...4_096).contains(headerSize), currentLBA > 0 else { continue }
            return true
        }
        return false
    }

    private static func littleEndianUInt32(_ data: Data, offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { return 0 }
        return data[offset..<(offset + 4)].enumerated().reduce(0) {
            $0 | (UInt32($1.element) << UInt32($1.offset * 8))
        }
    }

    private static func littleEndianUInt64(_ data: Data, offset: Int) -> UInt64 {
        guard offset >= 0, offset + 8 <= data.count else { return 0 }
        return data[offset..<(offset + 8)].enumerated().reduce(0) {
            $0 | (UInt64($1.element) << UInt64($1.offset * 8))
        }
    }
}

/// Conservative built-in detection. A result is supported only when its boot-critical files exist.
public struct BundledISOClassifier: ISOClassifying {
    private let manifest: PXECore.BootRecipeManifest
    private let packID: String?
    private let packVersion: String?
    private let manifestSHA256: String?

    public init(
        manifest: PXECore.BootRecipeManifest = .builtIn,
        packID: String? = nil,
        packVersion: String? = nil,
        manifestSHA256: String? = nil
    ) {
        self.manifest = manifest
        self.packID = packID
        self.packVersion = packVersion
        self.manifestSHA256 = manifestSHA256
    }

    public func classify(sourceFilename: String, mountedAt root: URL?) async throws -> ISOClassification {
        var result = try await classifyMounted(sourceFilename: sourceFilename, mountedAt: root)
        if let root {
            if result.family != .unknown, result.family != .windows10, result.family != .windows11,
               let veto = mountedLinuxArchitectureVeto(in: root) {
                // Keep useful recognition, but contradictory or non-x64 media
                // cannot retain an x64 recipe, boot assets, or firmware claim.
                result.architecture = veto.architecture
                result.supportedFirmware = []
                result.requiredRelativePaths = []
                result.recipeID = nil
                result.kernelArguments = nil
                result.recipePackID = nil
                result.recipePackVersion = nil
                result.recipePackManifestSHA256 = nil
                result.recommendation = veto.message
            }
            result.observedFirmware = Self.observedFirmware(in: root)
        }
        return result
    }

    private func classifyMounted(sourceFilename: String, mountedAt root: URL?) async throws -> ISOClassification {
        let lowerName = sourceFilename.lowercased()
        guard let root else { return classificationFromFilename(lowerName) }

        let diskInfo = (readSmallText(".disk/info", in: root) ?? "").lowercased()
        let treeInfo = (readSmallText(".treeinfo", in: root) ?? "").lowercased()
        let contentFamilies = mountedLinuxIdentityFamilies(diskInfo: diskInfo, treeInfo: treeInfo)
        let windowsSetupPresent = exists("sources/boot.wim", in: root) && exists("boot/bcd", in: root)
        guard contentFamilies.count <= 1,
              !windowsSetupPresent || contentFamilies.isEmpty else {
            return unsupported(
                named: "Unrecognized ISO",
                reason: "Conflicting operating-system identity metadata was found. Review the source media before preparing this image."
            )
        }
        let contentFamily = contentFamilies.first
        let allowsFilenameFallback = contentFamily == nil

        if windowsSetupPresent {
            // Never use the filename to decide Windows 10 versus 11 once the
            // media is mounted. Vendors routinely rename Windows 11 media
            // with a Windows 10-era filename. Prefer the immutable build
            // metadata shipped in the media; filename fallback is retained
            // only for the no-mount/unverified path above.
            let productText = [
                "sources/product.ini",
                "sources/idwbinfo.txt",
                "autorun.inf",
            ]
            .compactMap { readSmallText($0, in: root) }
            .joined(separator: "\n")
            let build = windowsBuild(in: productText)
            // A number of current Microsoft images ship a deliberately small
            // idwbinfo.txt containing only build-channel flags.  When that
            // happens there is no trustworthy mounted-text signal to
            // distinguish the family, but the original filename is still a
            // useful bounded presentation hint.  Keep an explicit Windows 10
            // token authoritative and never let this hint change readiness or
            // publication policy (both remain independently gated).
            let filenameSignalsWindows11 = lowerName.range(
                of: #"(?i)(?:windows|win)[ _.-]?11(?:\b|[_-])"#,
                options: .regularExpression
            ) != nil
            let productSignalsWindows10 = productText.range(
                of: #"(?i)windows\s*10"#,
                options: .regularExpression
            ) != nil
            let isWindows11 = build >= 22_000
                || productText.range(of: #"(?i)windows\s*11"#, options: .regularExpression) != nil
                || (build == 0 && !productSignalsWindows10 && filenameSignalsWindows11)
            return ISOClassification(
                family: isWindows11 ? .windows11 : .windows10,
                displayName: isWindows11 ? "Windows 11" : "Windows 10",
                version: build > 0 ? String(build) : nil,
                recommendation: "Windows boot publication is disabled until its release matrix and complete delivery path pass qualification. Keep this image in Action Required."
            )
        }

        if contentFamily == .ubuntu || (allowsFilenameFallback && lowerName.contains("ubuntu")) {
            let paths = firstCompletePathSet(
                [["casper/vmlinuz", "casper/initrd"], ["install/vmlinuz", "install/initrd.gz"]],
                in: root
            )
            guard let paths else { return unsupported(named: "Ubuntu", reason: "Kernel and initrd were not found in a known layout.") }
            return validateLinuxRecipe(
                linux(.ubuntu, name: "Ubuntu", filename: lowerName, info: diskInfo, paths: paths),
                mountedAt: root,
                volumeLabel: diskInfo.isEmpty ? filenameLabel(lowerName) : diskInfo
            )
        }

        if contentFamily == .debian || (allowsFilenameFallback && lowerName.contains("debian")) {
            let paths = firstCompletePathSet(
                [["install.amd/vmlinuz", "install.amd/initrd.gz"], ["live/vmlinuz", "live/initrd.img"]],
                in: root
            )
            guard let paths else { return unsupported(named: "Debian", reason: "Kernel and initrd were not found in a known layout.") }
            var result = linux(.debian, name: "Debian", filename: lowerName, info: diskInfo, paths: paths)
            if paths.first?.hasPrefix("live/") == true {
                result.recommendation = "Debian Live requires its squashfs payload to be staged with a release-specific fetch argument."
            }
            return validateLinuxRecipe(
                result,
                mountedAt: root,
                volumeLabel: diskInfo.isEmpty ? filenameLabel(lowerName) : diskInfo
            )
        }

        if contentFamily == .fedora || (allowsFilenameFallback && lowerName.contains("fedora")) {
            let paths = ["images/pxeboot/vmlinuz", "images/pxeboot/initrd.img"]
            guard allExist(paths, in: root) else { return unsupported(named: "Fedora", reason: "PXE kernel assets are missing.") }
            var detected = linux(.fedora, name: "Fedora", filename: lowerName, info: treeInfo, paths: paths)
            detected.recommendation = "Fedora Anaconda requires an extracted install tree with .treeinfo; serving the ISO file as inst.stage2 is not supported."
            return validateLinuxRecipe(
                detected,
                mountedAt: root,
                volumeLabel: filenameLabel(lowerName)
            )
        }

        let mountedLabel = mountedVolumeLabel(root)
        let isCachyOS = allowsFilenameFallback && (lowerName.contains("cachyos")
            || mountedLabel?.lowercased().contains("cachyos") == true)
        let archLayoutPresent = exists("arch/boot/x86_64/vmlinuz-linux", in: root)
            || exists("arch/boot/x86_64/vmlinuz-linux-cachyos", in: root)
        if isCachyOS {
            let candidateSets = [
                ["arch/boot/x86_64/vmlinuz-linux-cachyos", "arch/boot/x86_64/initramfs-linux-cachyos.img"],
                ["arch/boot/x86_64/vmlinuz-linux", "arch/boot/x86_64/initramfs-linux.img"],
                ["arch/boot/x86_64/vmlinuz-linux", "arch/boot/x86_64/initramfs-linux-fallback.img"],
            ]
            guard let paths = firstCompletePathSet(candidateSets, in: root) else {
                return unsupported(named: "CachyOS", reason: "CachyOS boot assets are missing.")
            }
            var result = linux(.custom, name: "CachyOS", filename: lowerName, info: "", paths: paths)
            result.detectedBaseFamily = .archLinux
            result.recommendation = "CachyOS is detection-only until its derivative payload, microcode ordering, and release-specific source are qualified."
            return validateLinuxRecipe(
                result,
                mountedAt: root,
                // A temporary extraction directory has the host volume label,
                // not the ISO label. The family signal is already bounded by
                // the mounted CachyOS layout and remains detection-only, so
                // use the canonical derivative label for recipe matching.
                volumeLabel: mountedLabel?.lowercased().contains("cachyos") == true
                    ? mountedLabel
                    : "CachyOS"
            )
        }
        if contentFamily == .archLinux || archLayoutPresent
                || (allowsFilenameFallback && lowerName.contains("archlinux")) {
            let candidateSets = [
                ["arch/boot/x86_64/vmlinuz-linux", "arch/boot/x86_64/initramfs-linux.img"],
                ["arch/boot/x86_64/vmlinuz-linux-cachyos", "arch/boot/x86_64/initramfs-linux-cachyos.img"],
                ["arch/boot/x86_64/vmlinuz-linux", "arch/boot/x86_64/initramfs-linux-fallback.img"],
            ]
            guard let paths = firstCompletePathSet(candidateSets, in: root) else {
                return unsupported(named: "Arch Linux", reason: "Arch boot assets are missing.")
            }
            var result = linux(.archLinux, name: "Arch Linux", filename: lowerName, info: "", paths: paths)
            result.recommendation = "Arch requires its complete archiso payload tree; this importer currently extracts only bootstrap assets."
            return validateLinuxRecipe(
                result,
                mountedAt: root,
                volumeLabel: mountedVolumeLabel(root) ?? filenameLabel(lowerName)
            )
        }
        return classificationFromFilename(lowerName)
    }

    /// Identity fields in mounted media take precedence over a user-renamable
    /// filename. These observations select a family; all asset, recipe and
    /// release checks still run, and conflicting declarations remain blocked.
    private func mountedLinuxIdentityFamilies(
        diskInfo: String,
        treeInfo: String
    ) -> Set<PXECore.OperatingSystemFamily> {
        var families = Set<PXECore.OperatingSystemFamily>()
        for rawLine in diskInfo.split(whereSeparator: \.isNewline) {
            let line = metadataLineWithoutComment(rawLine)
            if line.range(of: #"^ubuntu(?:-server)?\s+[0-9]"#, options: .regularExpression) != nil {
                families.insert(.ubuntu)
            } else if line.range(of: #"^debian(?:\s+gnu/linux)?\s+[0-9]"#, options: .regularExpression) != nil {
                families.insert(.debian)
            } else if line.range(of: #"^arch\s+linux\s+[0-9]"#, options: .regularExpression) != nil {
                families.insert(.archLinux)
            }
        }
        var inGeneral = false
        for rawLine in treeInfo.split(whereSeparator: \.isNewline) {
            let line = metadataLineWithoutComment(rawLine)
            guard !line.isEmpty, !line.hasPrefix("#"), !line.hasPrefix(";") else { continue }
            if line.hasPrefix("[") {
                inGeneral = line == "[general]"
                continue
            }
            guard inGeneral else { continue }
            let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2,
                  parts[0].trimmingCharacters(in: .whitespaces) == "family" else { continue }
            switch parts[1].trimmingCharacters(in: .whitespaces) {
            case "ubuntu", "ubuntu server": families.insert(.ubuntu)
            case "debian", "debian gnu/linux": families.insert(.debian)
            case "fedora", "fedora linux": families.insert(.fedora)
            case "arch linux", "archlinux": families.insert(.archLinux)
            default: break
            }
        }
        return families
    }

    private func metadataLineWithoutComment(_ rawLine: Substring) -> String {
        let line = rawLine.prefix(while: { $0 != "#" }).trimmingCharacters(in: .whitespaces)
        return line.hasPrefix(";") ? "" : line
    }

    /// A veto over explicit mounted declarations, not an ARM boot recipe or
    /// a machine-header verifier. Read explicit architecture tokens from
    /// identity headers without imposing a complete prose format, using the
    /// existing bounded, no-symlink metadata readers.
    private func mountedLinuxArchitectureVeto(
        in root: URL
    ) -> (architecture: ImageArchitecture, message: String)? {
        var declarations = Set<PXECore.MachineArchitecture>()
        var unsupportedArchitecture = false
        func observe(_ value: String) {
            switch value {
            case "amd64", "x86_64", "x64": _ = declarations.insert(.x86_64)
            case "arm64", "aarch64": _ = declarations.insert(.arm64)
            case "i386", "i486", "i586", "i686": _ = declarations.insert(.i386)
            default: unsupportedArchitecture = true
            }
        }
        let architecturePattern = #"(?<![a-z0-9_])(amd64|x86_64|x64|arm64|aarch64|i386|i486|i586|i686|armhf|armel|riscv64|ppc64el|s390x)(?![a-z0-9_])"#
        guard let architectureTokens = try? NSRegularExpression(pattern: architecturePattern) else {
            return (.unknown, "The media identity metadata could not be checked. Review this image before preparing it.")
        }
        let diskInfo = (readSmallText(".disk/info", in: root) ?? "").lowercased()
        for rawLine in diskInfo.split(whereSeparator: \.isNewline) {
            let line = metadataLineWithoutComment(rawLine)
            guard line.range(
                of: #"^(ubuntu(?:-server)?|debian(?:\s+gnu/linux)?|arch\s+linux)\s+[0-9]"#,
                options: .regularExpression
            ) != nil else { continue }
            let range = NSRange(line.startIndex..., in: line)
            for match in architectureTokens.matches(in: line, range: range) {
                if let architectureRange = Range(match.range(at: 1), in: line) {
                    observe(String(line[architectureRange]))
                }
            }
        }
        let treeInfo = (readSmallText(".treeinfo", in: root) ?? "").lowercased()
        var inGeneral = false
        for rawLine in treeInfo.split(whereSeparator: \.isNewline) {
            let line = metadataLineWithoutComment(rawLine)
            guard !line.isEmpty, !line.hasPrefix("#"), !line.hasPrefix(";") else { continue }
            if line.hasPrefix("[") {
                inGeneral = line == "[general]"
                continue
            }
            guard inGeneral else { continue }
            let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2,
                  parts[0].trimmingCharacters(in: .whitespaces) == "arch" else { continue }
            observe(parts[1].trimmingCharacters(in: .whitespaces))
        }
        let hasARM64Loader = exists("EFI/BOOT/BOOTAA64.EFI", in: root)
            || exists("efi/boot/bootaa64.efi", in: root)
        let hasX64Loader = exists("EFI/BOOT/BOOTX64.EFI", in: root)
            || exists("efi/boot/bootx64.efi", in: root)
        var declaredOrLoaderTargets = declarations
        if hasARM64Loader { declaredOrLoaderTargets.insert(.arm64) }
        if hasX64Loader { declaredOrLoaderTargets.insert(.x86_64) }
        if declaredOrLoaderTargets.count > 1 {
            return (.unknown, "Conflicting architecture declarations or EFI boot targets were found. Review this media before using an x64 boot recipe.")
        }
        if unsupportedArchitecture {
            return (.unknown, "The media declares an unsupported architecture. Current boot recipes require x64 media; review this image before preparing it.")
        }
        if declarations == [.arm64] {
            return (.arm64, "ARM64 media was recognized. Current boot recipes support x64 media; keep this image for review.")
        }
        if declarations == [.i386] {
            return (.unknown, "This media declares a 32-bit architecture. Current boot recipes support x64 media; keep this image for review.")
        }
        if hasARM64Loader {
            // A loader target alone does not identify the installed OS or the
            // kernel architecture; use it only to veto assumed x64 readiness.
            return (.unknown, "An ARM64 EFI boot target was found. The OS architecture is not verified for the current x64 recipes; review this image before preparing it.")
        }
        return nil
    }

    /// Reports only standard BIOS/UEFI loader files found in a mounted ISO.
    /// This is intentionally separate from `supportedFirmware`: seeing a
    /// loader does not prove its firmware chain, signatures, or PXE readiness.
    public static func observedFirmware(in root: URL) -> Set<FirmwareKind> {
        var result = Set<FirmwareKind>()
        let uefiCandidates = [
            "efi/boot/bootx64.efi", "EFI/BOOT/BOOTX64.EFI",
            "efi/microsoft/boot/bootmgfw.efi", "EFI/Microsoft/Boot/bootmgfw.efi",
        ]
        if uefiCandidates.contains(where: { observedRegularNonEmptyFile($0, in: root) }) {
            result.insert(.uefiX64)
        }

        let biosCandidates = [
            "isolinux/isolinux.bin", "isolinux/ldlinux.c32",
            "syslinux/syslinux.cfg", "boot/grub/i386-pc/core.img",
        ]
        if biosCandidates.contains(where: { observedRegularNonEmptyFile($0, in: root) }) {
            result.insert(.bios)
        }
        return result
    }

    private static func observedRegularNonEmptyFile(_ relativePath: String, in root: URL) -> Bool {
        let url = root.appendingPathComponent(relativePath)
        var info = stat()
        guard lstat(url.path, &info) == 0,
              info.st_mode & S_IFMT == S_IFREG,
              info.st_size > 0 else { return false }
        return true
    }

    private func classificationFromFilename(_ lowerName: String) -> ISOClassification {
        if let derivative = Self.derivativeFilenameHint(forLowercased: lowerName) { return derivative }
        return ISOClassification(
            family: .unknown,
            displayName: "Unverified ISO",
            recommendation: "Filename text is not boot-readiness evidence. Mount inspection and a qualified recipe are required before advertising this image."
        )
    }

    /// Returns only the bounded metadata implied by an explicit derivative
    /// filename. Callers must keep the result unqualified: it has no recipe,
    /// firmware modes, or boot-critical paths.
    static func derivativeFilenameHint(for sourceFilename: String) -> ISOClassification? {
        derivativeFilenameHint(forLowercased: sourceFilename.lowercased())
    }

    private static func derivativeFilenameHint(forLowercased lowerName: String) -> ISOClassification? {
        let derivative: (name: String, base: OperatingSystemFamily)? = if lowerName.contains("cachyos") {
            ("CachyOS", .archLinux)
        } else if lowerName.contains("nobara") {
            ("Nobara", .fedora)
        } else if lowerName.contains("bazzite") {
            ("Bazzite", .fedora)
        } else if lowerName.contains("pop!_os") || lowerName.contains("pop-os") || lowerName.contains("pop_os") {
            ("Pop!_OS", .ubuntu)
        } else {
            nil
        }
        guard let derivative else { return nil }
        return ISOClassification(
            family: .custom,
            displayName: derivative.name,
            recommendation: "\(derivative.name) was detected from its filename only. Mount inspection and a complete derivative payload are required before firmware or client-publication claims.",
            detectedBaseFamily: derivative.base
        )
    }

    private func linux(
        _ family: OperatingSystemFamily,
        name: String,
        filename: String,
        info: String,
        paths: [String]
    ) -> ISOClassification {
        ISOClassification(
            family: family,
            displayName: name,
            version: firstVersion(in: info.isEmpty ? filename : info),
            architecture: .x86_64,
            supportedFirmware: [.bios, .uefiX64],
            requiredRelativePaths: paths
        )
    }

    private func validateLinuxRecipe(
        _ detected: ISOClassification,
        mountedAt root: URL,
        volumeLabel: String?
    ) -> ISOClassification {
        var result = detected
        let paths = knownRecipePaths.filter { exists($0, in: root) }
        guard let inspection = try? PXECore.ISOInspection(
            volumeLabel: volumeLabel,
            architecture: .x86_64,
            release: result.version,
            rawRelativePaths: paths
        ) else {
            result.recommendation = result.recommendation
                ?? "The ISO layout could not be represented safely for recipe matching."
            return result
        }
        let expectedFamily = result.family.coreFamily
        guard let match = PXECore.RecipeMatcher.rankedMatches(
            in: manifest,
            inspection: inspection
        ).first(where: { $0.recipe.family == expectedFamily }) else {
            result.recommendation = result.recommendation
                ?? "No bundled recipe matches this ISO's family, architecture, and boot layout."
            return result
        }
        if match.recipe.readinessTier != .ready || match.recipe.installationSourceStrategy == .incomplete {
            result.recipeID = match.recipe.id
            result.kernelArguments = match.recipe.kernelArguments
            result.recipePackID = packID
            result.recipePackVersion = packVersion
            result.recipePackManifestSHA256 = manifestSHA256
            result.recommendation = result.recommendation
                ?? match.recipe.limitations.first
                ?? "This recipe is detection-only and remains Action Required."
            return result
        }
        guard let release = result.version,
              match.recipe.validatedReleasePatterns.contains(where: { releaseMatches($0, release: release) }) else {
            let releaseText = result.version ?? "unknown"
            result.recommendation = result.recommendation
                ?? "Release \(releaseText) is outside the validated range for \(match.recipe.displayName)."
            return result
        }
        result.recipeID = match.recipe.id
        result.kernelArguments = match.recipe.kernelArguments
        result.recipePackID = packID
        result.recipePackVersion = packVersion
        result.recipePackManifestSHA256 = manifestSHA256
        var firmware = Set<FirmwareKind>()
        if match.recipe.supportedFirmware.contains(.legacyBIOS) { firmware.insert(.bios) }
        if match.recipe.supportedFirmware.contains(.uefiX64) { firmware.insert(.uefiX64) }
        // Recipe metadata alone cannot verify imported child payload signatures.
        // Secure Boot remains unadvertised until a later verifier records that evidence.
        result.supportedFirmware = firmware
        return result
    }

    private func releaseMatches(_ pattern: String, release: String) -> Bool {
        let pattern = pattern.lowercased()
        let release = release.lowercased()
        if pattern.hasSuffix("*") { return release.hasPrefix(pattern.dropLast()) }
        return release == pattern
    }

    private var knownRecipePaths: [String] {
        [
            "casper/vmlinuz", "casper/initrd", "casper/initrd.lz", "casper/initrd.gz",
            "install.amd/vmlinuz", "install.amd/initrd.gz", "live/vmlinuz", "live/initrd.img",
            "images/pxeboot/vmlinuz", "images/pxeboot/initrd.img",
            "arch/boot/x86_64/vmlinuz-linux", "arch/boot/x86_64/initramfs-linux.img",
            "sources/boot.wim", "boot/bcd", "boot/boot.sdi", "bootmgr", "efi/microsoft/boot/bootmgfw.efi",
            "boot/grub/efi.img", ".disk/info", "isolinux/menu.cfg", "boot/grub/grub.cfg"
        ]
    }

    private func filenameLabel(_ filename: String) -> String {
        filename.hasSuffix(".iso") ? String(filename.dropLast(4)) : filename
    }

    private func mountedVolumeLabel(_ root: URL) -> String? {
        try? root.resourceValues(forKeys: [.volumeNameKey]).volumeName
    }

    private func unsupported(named name: String, reason: String) -> ISOClassification {
        ISOClassification(family: .unknown, displayName: name, recommendation: reason)
    }

    private func exists(_ relativePath: String, in root: URL) -> Bool {
        regularNonEmptyFile(relativePath, in: root) != nil
    }

    private func allExist(_ paths: [String], in root: URL) -> Bool {
        paths.allSatisfy { exists($0, in: root) }
    }

    private func firstCompletePathSet(_ candidates: [[String]], in root: URL) -> [String]? {
        candidates.first { allExist($0, in: root) }
    }

    private func readSmallText(_ relativePath: String, in root: URL) -> String? {
        guard let url = regularNonEmptyFile(relativePath, in: root) else { return nil }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 256 * 1_024) else { return nil }
        // Windows metadata files such as sources/idwbinfo.txt and
        // sources/product.ini are frequently UTF-16LE (with or without a
        // BOM). A failed UTF-8 decode must not silently turn mounted Windows
        // 11 media into the filename-based Windows 10 fallback.
        if let utf8 = String(data: data, encoding: .utf8), !utf8.contains("\0") {
            return utf8
        }
        if let littleEndian = String(data: data, encoding: .utf16LittleEndian) {
            return littleEndian
        }
        return String(data: data, encoding: .utf16BigEndian)
    }

    private func regularNonEmptyFile(_ relativePath: String, in root: URL) -> URL? {
        guard (try? PXECore.ManagedRelativePath(
            rawValue: relativePath,
            allowHiddenComponents: true
        )) != nil else { return nil }
        let canonicalRoot = root.standardizedFileURL
        var rootInfo = stat()
        guard lstat(canonicalRoot.path, &rootInfo) == 0,
              rootInfo.st_mode & S_IFMT == S_IFDIR else { return nil }
        var current = canonicalRoot
        let components = relativePath.split(separator: "/").map(String.init)
        guard !components.isEmpty else { return nil }
        for (index, component) in components.enumerated() {
            current.appendPathComponent(component)
            var info = stat()
            guard lstat(current.path, &info) == 0,
                  info.st_mode & S_IFMT != S_IFLNK else { return nil }
            if index < components.count - 1 {
                guard info.st_mode & S_IFMT == S_IFDIR else { return nil }
            } else {
                guard info.st_mode & S_IFMT == S_IFREG, info.st_size > 0 else { return nil }
            }
        }
        return current
    }

    private func windowsBuild(in text: String) -> Int {
        let patterns = [
            #"(?i)\b(?:build(?:number|\s+number)?|buildlab(?:ex)?|currentbuild(?:number)?)\s*[:=]\s*[\"']?(?:10\.0\.)?(\d{4,6})\b"#,
            #"\b10\.0\.(\d{4,6})(?:\.\d+)?\b"#,
        ]
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        var candidates: [Int] = []
        for pattern in patterns {
            guard let expression = try? NSRegularExpression(pattern: pattern) else { continue }
            for match in expression.matches(in: text, range: range) {
                guard let swiftRange = Range(match.range(at: 1), in: text),
                      let build = Int(text[swiftRange]) else { continue }
                candidates.append(build)
            }
        }
        // Some vendor metadata omits the key but includes a dotted NT build
        // string. Keep this fallback bounded to plausible Windows builds and
        // only use it after the keyed forms above.
        if candidates.isEmpty,
           let expression = try? NSRegularExpression(pattern: #"\b(?:10\.0\.)?(\d{5})(?:\.\d+)?\b"#) {
            for match in expression.matches(in: text, range: range) {
                guard let swiftRange = Range(match.range(at: 1), in: text),
                      let build = Int(text[swiftRange]), build >= 10_000 else { continue }
                candidates.append(build)
            }
        }
        return candidates.max() ?? 0
    }

    private func firstVersion(in text: String) -> String? {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        let patterns = [
            #"(?im)^\s*(?:version|version_id)\s*=\s*\"?([0-9]{1,4}(?:\.[0-9]{1,2}){0,2})"#,
            #"\b((?:\d{4}|\d{2})(?:\.\d{1,2}){1,2})\b"#,
        ]
        for pattern in patterns {
            let expression = try? NSRegularExpression(pattern: pattern)
            if let match = expression?.firstMatch(in: text, range: range),
               let swiftRange = Range(match.range(at: 1), in: text) {
                return String(text[swiftRange])
            }
        }
        return nil
    }
}
