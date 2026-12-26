import Foundation
import PXECore

public enum LocalModelVerdictAbstentionReason: String, Equatable, Sendable {
    case modelAbstained, invalidConfidence, belowUsefulConfidence, notISO9660
    case unboundedEvidence, incompleteEvidence, malformedMetadata
    case unsupportedFamily, unsupportedArchitecture
    case missingFamilyEvidence, missingArchitectureEvidence
    case conflictingFamilyEvidence, conflictingArchitectureEvidence
    case familyContradictsEvidence, architectureContradictsEvidence
}

public enum LocalModelVerdictGroundingDecision: Equatable, Sendable {
    case accepted(GemmaEvidenceVerdict)
    case abstained(LocalModelVerdictAbstentionReason)
}

/// A veto over the original parser/source-bound inspection bundle, never a
/// replacement classifier. Only the verified service bridge supplies WIM facts.
/// Acceptance preserves the model's exact answer and grants no media authority.
public enum LocalModelVerdictGrounding {
    public static func validate(
        _ verdict: GemmaEvidenceVerdict,
        against evidence: ISOEvidenceBundle
    ) -> LocalModelVerdictGroundingDecision {
        guard verdict.confidence.isFinite, (0...1).contains(verdict.confidence) else {
            return .abstained(.invalidConfidence)
        }
        guard verdict.family != .unknown, verdict.architecture != .unknown else {
            return .abstained(.modelAbstained)
        }
        guard verdict.confidence >= GemmaVerdictEnrichment.minimumUsefulConfidence else {
            return .abstained(.belowUsefulConfidence)
        }
        guard verdict.family != .custom else { return .abstained(.unsupportedFamily) }
        guard evidence.windowsInspection?.isBounded != false else { return .abstained(.malformedMetadata) }
        guard evidence.iso9660 || evidence.windowsInspection != nil else { return .abstained(.notISO9660) }
        guard evidence.interestingFiles.count <= ISOEvidenceBundleExtractor.maximumInterestingFiles,
              evidence.observedStrings.count <= ISOEvidenceBundleExtractor.maximumObservedStrings,
              evidence.kernelCandidates.count <= ISOEvidenceBundleExtractor.maximumKernelCandidates,
              evidence.initrdCandidates.count <= ISOEvidenceBundleExtractor.maximumInitrdCandidates,
              evidence.efiFiles.count <= 8,
              evidence.interestingFiles.allSatisfy({ $0.key.utf8.count <= 1_024 && $0.value.utf8.count <= 4_096 }),
              (evidence.kernelCandidates + evidence.initrdCandidates + evidence.efiFiles).allSatisfy({ $0.utf8.count <= 1_024 }) else {
            return .abstained(.unboundedEvidence)
        }
        // Saturated bounded lists/prefixes cannot establish absence of conflict.
        guard evidence.interestingFiles.count < ISOEvidenceBundleExtractor.maximumInterestingFiles,
              evidence.kernelCandidates.count < ISOEvidenceBundleExtractor.maximumKernelCandidates,
              evidence.initrdCandidates.count < ISOEvidenceBundleExtractor.maximumInitrdCandidates else {
            return .abstained(.incompleteEvidence)
        }
        guard (evidence.kernelCandidates + evidence.initrdCandidates + evidence.efiFiles).allSatisfy({ normalizedPath($0) != nil }),
              evidence.efiFiles.allSatisfy({
                  ["efi/boot/bootx64.efi", "efi/boot/bootaa64.efi"].contains(normalizedPath($0) ?? "")
              }) else { return .abstained(.malformedMetadata) }

        var facts = Facts()
        if let inspection = evidence.windowsInspection {
            facts.families.insert(.windows)
            facts.architectures.insert(inspection.architecture)
        }
        var normalizedMetadata = Set<String>()
        for (path, prefix) in evidence.interestingFiles {
            guard let path = normalizedPath(path) else { return .abstained(.malformedMetadata) }
            guard path == ".disk/info" || path == ".treeinfo"
                    || (path.hasSuffix("/.treeinfo") && path.split(separator: "/").count == 2) else { continue }
            guard normalizedMetadata.insert(path).inserted else { return .abstained(.malformedMetadata) }
            guard prefix.utf8.count < ISOEvidenceBundleExtractor.maximumInterestingFilePrefix else {
                return .abstained(.incompleteEvidence)
            }
            if path == ".disk/info" { facts.observeDiskInfo(prefix) }
            else { facts.observeTreeInfo(prefix) }
        }
        if facts.malformed { return .abstained(.malformedMetadata) }
        if facts.unsupportedFamily { return .abstained(.unsupportedFamily) }
        if facts.unsupportedArchitecture { return .abstained(.unsupportedArchitecture) }

        let coarse = BoundedLibrarySourceDiscoveryInspector.family(from: evidence)
        let windows = evidence.windowsMedia.sourcesBootWIM && evidence.windowsMedia.bootBCD
            && evidence.windowsMedia.bootSDI && evidence.windowsMedia.bootManager
        if windows { facts.families.insert(.windows) }
        // The existing helper deliberately refuses simultaneous Windows/Linux
        // marker sets. Neither its Linux result nor generic paths prove a distro.
        if windows, coarse != .windows { return .abstained(.conflictingFamilyEvidence) }
        if evidence.windowsInspection != nil,
           !evidence.kernelCandidates.isEmpty, !evidence.initrdCandidates.isEmpty {
            return .abstained(.conflictingFamilyEvidence)
        }

        let kernels = Set(evidence.kernelCandidates.compactMap(normalizedPath))
        let initrds = Set(evidence.initrdCandidates.compactMap(normalizedPath))
        // These exact pairs already occur in the deterministic classifier and
        // recipes. A directory prefix or arbitrary descendant is not a pair.
        let namedLayouts: [(String, String, MachineArchitecture)] = [
            ("install.amd/vmlinuz", "install.amd/initrd.gz", .x86_64),
            ("arch/boot/x86_64/vmlinuz-linux", "arch/boot/x86_64/initramfs-linux.img", .x86_64),
            ("arch/boot/x86_64/vmlinuz-linux", "arch/boot/x86_64/initramfs-linux-fallback.img", .x86_64),
            ("arch/boot/x86_64/vmlinuz-linux-cachyos", "arch/boot/x86_64/initramfs-linux-cachyos.img", .x86_64),
        ]
        for (kernel, initrd, architecture) in namedLayouts
            where kernels.contains(kernel) && initrds.contains(initrd) {
            facts.architectures.insert(architecture)
        }

        var loaderArchitectures = Set<MachineArchitecture>()
        for path in evidence.efiFiles.compactMap(normalizedPath) {
            if path == "efi/boot/bootx64.efi" { loaderArchitectures.insert(.x86_64) }
            if path == "efi/boot/bootaa64.efi" { loaderArchitectures.insert(.arm64) }
        }
        // Complete Windows setup markers plus one EFI target permit only a
        // review-required boot-target architecture suggestion. No WIM machine
        // headers were read, so this never proves installed payload architecture.
        if coarse == .windows { facts.architectures.formUnion(loaderArchitectures) }

        guard facts.families.count <= 1 else { return .abstained(.conflictingFamilyEvidence) }
        guard facts.architectures.union(loaderArchitectures).count <= 1 else {
            return .abstained(.conflictingArchitectureEvidence)
        }
        guard let family = facts.families.first else { return .abstained(.missingFamilyEvidence) }
        guard let architecture = facts.architectures.first else { return .abstained(.missingArchitectureEvidence) }
        guard family == verdict.family else { return .abstained(.familyContradictsEvidence) }
        guard architecture == verdict.architecture else { return .abstained(.architectureContradictsEvidence) }
        return .accepted(verdict)
    }

    private struct Facts {
        var families = Set<PXECore.OperatingSystemFamily>()
        var architectures = Set<MachineArchitecture>()
        var unsupportedFamily = false
        var unsupportedArchitecture = false
        var malformed = false

        mutating func observeDiskInfo(_ prefix: String) {
            // Accept only complete canonical header forms. Architecture occupies
            // one explicit field; arbitrary later words never become evidence.
            let pattern = #"^(ubuntu(?:-server)?|debian(?:\s+gnu/linux)?|arch\s+linux)\s+([0-9]+(?:\.[0-9]+)*)(?:\s+lts)?(?:\s+([a-z0-9_]+))?(?:\s+(?:netinst|dvd|cd|live))?$"#
            // Actual Ubuntu release media uses a quoted codename and dated
            // Release field. The architecture is still an exact dedicated field.
            let releasePattern = #"^(ubuntu(?:-server)?)\s+([0-9]+(?:\.[0-9]+)*)(?:\s+lts)?\s+"[a-z][a-z -]{0,63}"\s+-\s+release\s+([a-z0-9_]+)\s+\([0-9]{8}\)$"#
            guard let expression = try? NSRegularExpression(pattern: pattern),
                  let releaseExpression = try? NSRegularExpression(pattern: releasePattern) else {
                malformed = true
                return
            }
            for rawLine in prefix.split(whereSeparator: \.isNewline) {
                let line = rawLine.trimmingCharacters(in: .whitespaces).lowercased()
                let isIdentityHeader = line.range(
                    of: #"^(ubuntu(?:-server)?|debian(?:\s+gnu/linux)?|arch\s+linux)\s+"#,
                    options: .regularExpression
                ) != nil
                guard isIdentityHeader else { continue }
                let range = NSRange(line.startIndex..., in: line)
                guard let match = expression.firstMatch(in: line, range: range)
                        ?? releaseExpression.firstMatch(in: line, range: range),
                      let familyRange = Range(match.range(at: 1), in: line) else {
                    malformed = true
                    continue
                }
                let declaredFamily = String(line[familyRange])
                if declaredFamily.hasPrefix("ubuntu") { families.insert(.ubuntu) }
                else if declaredFamily.hasPrefix("debian") { families.insert(.debian) }
                else { families.insert(.archLinux) }
                if let architectureRange = Range(match.range(at: 3), in: line) {
                    if let architecture = LocalModelVerdictGrounding.architectureAlias(String(line[architectureRange])) {
                        architectures.insert(architecture)
                    } else { unsupportedArchitecture = true }
                }
            }
        }

        mutating func observeTreeInfo(_ prefix: String) {
            var general = false
            for rawLine in prefix.split(whereSeparator: \.isNewline) {
                let line = rawLine.trimmingCharacters(in: .whitespaces).lowercased()
                guard !line.isEmpty, !line.hasPrefix("#"), !line.hasPrefix(";") else { continue }
                if line.hasPrefix("[") {
                    guard line.hasSuffix("]") else { malformed = true; continue }
                    general = line == "[general]"
                    continue
                }
                guard general else { continue }
                let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                guard parts.count == 2 else { malformed = true; continue }
                let key = parts[0].trimmingCharacters(in: .whitespaces)
                let value = parts[1].trimmingCharacters(in: .whitespaces)
                if key == "family" {
                    switch value {
                    case "fedora", "fedora linux": families.insert(.fedora)
                    case "ubuntu", "ubuntu server": families.insert(.ubuntu)
                    case "debian", "debian gnu/linux": families.insert(.debian)
                    case "arch linux", "archlinux": families.insert(.archLinux)
                    default: unsupportedFamily = true
                    }
                } else if key == "arch" {
                    if let architecture = LocalModelVerdictGrounding.architectureAlias(value) { architectures.insert(architecture) }
                    else { unsupportedArchitecture = true }
                }
            }
        }
    }

    private static func architectureAlias(_ value: String) -> MachineArchitecture? {
        switch value {
        case "amd64", "x86_64", "x64": .x86_64
        case "arm64", "aarch64": .arm64
        case "i386", "i486", "i586", "i686": .i386
        default: nil
        }
    }

    private static func normalizedPath(_ value: String) -> String? {
        guard !value.isEmpty, !value.contains("\0"), !value.contains("\\"), !value.hasPrefix("/") else { return nil }
        let components = value.split(separator: "/", omittingEmptySubsequences: false)
        guard components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { return nil }
        return value.lowercased()
    }
}
