import Foundation
import PXECore

public enum SecureBootMediaPayloadRole: String, Codable, Sendable, CaseIterable {
    case distributionShim
    case kernel
    case initrd
}

public struct SecureBootMediaPayloadEvidence: Codable, Sendable, Equatable {
    public var role: SecureBootMediaPayloadRole
    public var relativePath: String
    public var byteCount: Int64
    public var fileSHA256: String
    public var authenticodeDigestSHA256: String?
    public var signerSubject: String?
    public var signerIssuer: String?
    public var signerNotAfter: String?
}

/// Exact server-side evidence for one OS payload chain. This does not turn on
/// Secure Boot: it proves only that the managed source and extracted bytes are
/// the audited inputs that Q2 must exercise on compatible firmware.
public struct SecureBootMediaQualification: Codable, Sendable, Equatable {
    public var qualificationID: String
    public var bootstrapQualificationID: String
    public var family: OperatingSystemFamily
    public var release: String
    public var architecture: ImageArchitecture
    public var isoByteCount: Int64
    public var isoSHA256: String
    public var activationState: SecureBootActivationState
    public var payloads: [SecureBootMediaPayloadEvidence]
    public var limitations: [String]

    public func validate() throws {
        guard (try? ManagedRelativePath(qualificationID)) != nil,
              (try? ManagedRelativePath(bootstrapQualificationID)) != nil,
              family == .ubuntu,
              release == "24.04.4",
              architecture == .x86_64,
              isoByteCount > 0,
              Self.isSHA256(isoSHA256),
              Set(payloads.map(\.role)) == Set(SecureBootMediaPayloadRole.allCases),
              Set(payloads.map(\.relativePath)).count == payloads.count,
              payloads.allSatisfy({ payload in
                  (try? ManagedRelativePath(payload.relativePath)) != nil
                      && payload.byteCount > 0
                      && Self.isSHA256(payload.fileSHA256)
              }) else {
            throw ServiceError.invalidConfiguration("The Secure Boot media qualification is malformed.")
        }
        for payload in payloads {
            switch payload.role {
            case .distributionShim, .kernel:
                guard payload.authenticodeDigestSHA256.map(Self.isSHA256) == true,
                      payload.signerSubject?.isEmpty == false,
                      payload.signerIssuer?.isEmpty == false,
                      payload.signerNotAfter?.isEmpty == false else {
                    throw ServiceError.invalidConfiguration("A signed Secure Boot payload is missing signer evidence.")
                }
            case .initrd:
                guard payload.authenticodeDigestSHA256 == nil,
                      payload.signerSubject == nil,
                      payload.signerIssuer == nil,
                      payload.signerNotAfter == nil else {
                    throw ServiceError.invalidConfiguration("The initrd must not be misrepresented as Authenticode signed.")
                }
            }
        }
    }

    public func matches(
        isoSHA256 candidateSHA256: String,
        isoByteCount candidateByteCount: Int64,
        extractedAssets: [ExtractedAssetIntegrityRecord]
    ) -> Bool {
        guard candidateSHA256 == isoSHA256,
              candidateByteCount == isoByteCount,
              (try? validate()) != nil else { return false }
        let expected = payloads.map {
            ExtractedAssetIntegrityRecord(
                relativePath: $0.relativePath,
                byteCount: $0.byteCount,
                sha256: $0.fileSHA256
            )
        }.sorted { $0.relativePath < $1.relativePath }
        return extractedAssets.sorted { $0.relativePath < $1.relativePath } == expected
    }

    private static func isSHA256(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy {
            (48...57).contains($0) || (97...102).contains($0)
        }
    }
}

public enum SecureBootMediaQualificationCatalog {
    public static let ubuntu24044Desktop = SecureBootMediaQualification(
        qualificationID: "ubuntu-24.04.4-desktop-amd64-secureboot",
        bootstrapQualificationID: SecureBootBootstrapProvenance.bundledIPXE200.qualificationID,
        family: .ubuntu,
        release: "24.04.4",
        architecture: .x86_64,
        isoByteCount: 6_655_619_072,
        isoSHA256: "3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e",
        activationState: .actionRequired,
        payloads: [
            SecureBootMediaPayloadEvidence(
                role: .distributionShim,
                relativePath: "EFI/boot/bootx64.efi",
                byteCount: 966_664,
                fileSHA256: "6fe6e1bcbe6cf6baec8e056d40361ca1aa715cc04ddcc2855351de060b84350b",
                authenticodeDigestSHA256: "724de6844dd0fe618ba5776c7bca0728be38a6544e24e44ef259b987b7abce80",
                signerSubject: "CN=Microsoft Windows UEFI Driver Publisher,O=Microsoft Corporation,L=Redmond,ST=Washington,C=US",
                signerIssuer: "CN=Microsoft Corporation UEFI CA 2011,O=Microsoft Corporation,L=Redmond,ST=Washington,C=US",
                signerNotAfter: "2024-10-16T19:53:24Z"
            ),
            SecureBootMediaPayloadEvidence(
                role: .kernel,
                relativePath: "casper/vmlinuz",
                byteCount: 16_738_376,
                fileSHA256: "d3f1cc6693d93fcf6663cd1e04d31031f41e8abd0c14b0ca953ef524a62e4489",
                authenticodeDigestSHA256: "2a14017f5ada57f66aa62b7343522e92bbfa578e9e68c83e75621e7e28e97cca",
                signerSubject: "CN=Canonical Ltd. Secure Boot Signing (2022 v1),OU=Secure Boot,O=Canonical Ltd.,ST=Isle of Man,C=GB",
                signerIssuer: "CN=Canonical Ltd. Master Certificate Authority,O=Canonical Ltd.,L=Douglas,ST=Isle of Man,C=GB",
                signerNotAfter: "2052-11-01T14:05:30Z"
            ),
            SecureBootMediaPayloadEvidence(
                role: .initrd,
                relativePath: "casper/initrd",
                byteCount: 85_387_847,
                fileSHA256: "b5dd55a35ccb0e43f597531f8c5fc27bf10169bbf675c4ac902980667f493f50",
                authenticodeDigestSHA256: nil,
                signerSubject: nil,
                signerIssuer: nil,
                signerNotAfter: nil
            )
        ],
        limitations: [
            "The distribution shim and kernel are signed; the initrd is server-integrity-bound but not Authenticode signed.",
            "The current iPXE first stage remains Action Required on post-CA-2011 firmware until Q2 evidence exists.",
            "HTTP and TFTP transport assumes the selected trusted home LAN."
        ]
    )

    public static let builtIn = [ubuntu24044Desktop]
}
