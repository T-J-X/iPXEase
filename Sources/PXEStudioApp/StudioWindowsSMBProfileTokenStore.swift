import CryptoKit
import Foundation
import Observation
import Security

enum StudioWindowsSMBProfileTokenState: String, Sendable {
    case ready
    case consumed
}

struct StudioWindowsSMBProfileTokenPresentation: Equatable, Sendable {
    let profileID: UUID
    let fingerprint: String
    let createdAt: Date
    var consumedAt: Date?

    var state: StudioWindowsSMBProfileTokenState {
        consumedAt == nil ? .ready : .consumed
    }
}

enum StudioWindowsSMBProfileTokenError: LocalizedError {
    case generationFailed(OSStatus)
    case unavailable

    var errorDescription: String? {
        switch self {
        case .generationFailed(let status):
            "IPXease could not generate a secure one-time SMB install token (Security status \(status))."
        case .unavailable:
            "This SMB profile's one-time install token has already been used. Regenerate it before starting another authenticated SMB transaction."
        }
    }
}

/// App-lifetime admission tokens for authenticated Windows SMB profiles.
///
/// These tokens are deliberately memory-only. The UI exposes only a SHA-256
/// fingerprint; the random capability is never copied, logged, serialized, or
/// handed to a view. The root helper still creates the separate cryptographic
/// WinPE credential handoff used by the live transaction.
@MainActor
@Observable
final class StudioWindowsSMBProfileTokenStore {
    @ObservationIgnored private var records: [UUID: TokenRecord] = [:]
    private(set) var presentations: [UUID: StudioWindowsSMBProfileTokenPresentation] = [:]

    private struct TokenRecord {
        var secret: [UInt8]
        let fingerprint: String
        let createdAt: Date

        mutating func zeroize() {
            _ = secret.withUnsafeMutableBytes { bytes in
                bytes.initializeMemory(as: UInt8.self, repeating: 0)
            }
            secret.removeAll(keepingCapacity: false)
        }
    }

    func presentation(for profileID: UUID) -> StudioWindowsSMBProfileTokenPresentation? {
        presentations[profileID]
    }

    func isReady(for profileID: UUID) -> Bool {
        guard let presentation = presentations[profileID],
              presentation.state == .ready,
              records[profileID]?.secret.isEmpty == false else {
            return false
        }
        return true
    }

    /// Generates launch-scoped tokens only for imported Windows profiles that
    /// explicitly select provider-managed authenticated SMB.
    func reconcile(profiles: [StudioBootProfile], images: [StudioBootImage]) {
        let windowsImageIDs = Set(
            images.lazy
                .filter { $0.family.coreFamily == .windows }
                .map(\.id)
        )
        let desiredProfileIDs = Set(
            profiles.lazy
                .filter {
                    $0.windowsSMBMode == .authenticatedSession
                        && $0.imageID.map(windowsImageIDs.contains) == true
                }
                .map(\.id)
        )

        for profileID in Array(records.keys) where !desiredProfileIDs.contains(profileID) {
            remove(profileID: profileID)
        }
        for profileID in desiredProfileIDs where presentations[profileID] == nil {
            do {
                try generate(profileID: profileID)
            } catch {
                // A missing token is fail-closed by capture admission. Keep the
                // profile visible so the operator can retry generation there.
                presentations.removeValue(forKey: profileID)
            }
        }
    }

    @discardableResult
    func regenerate(profileID: UUID) throws -> StudioWindowsSMBProfileTokenPresentation {
        remove(profileID: profileID)
        return try generate(profileID: profileID)
    }

    @discardableResult
    func consume(profileID: UUID, at date: Date = Date()) throws -> StudioWindowsSMBProfileTokenPresentation {
        guard var record = records.removeValue(forKey: profileID),
              var presentation = presentations[profileID],
              presentation.consumedAt == nil else {
            throw StudioWindowsSMBProfileTokenError.unavailable
        }
        record.zeroize()
        presentation.consumedAt = date
        presentations[profileID] = presentation
        return presentation
    }

    func dropAll() {
        for profileID in Array(records.keys) {
            remove(profileID: profileID)
        }
        presentations.removeAll(keepingCapacity: false)
    }

    @discardableResult
    private func generate(profileID: UUID) throws -> StudioWindowsSMBProfileTokenPresentation {
        var secret = [UInt8](repeating: 0, count: 32)
        let status = secret.withUnsafeMutableBytes { bytes in
            guard let baseAddress = bytes.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, bytes.count, baseAddress)
        }
        guard status == errSecSuccess else {
            _ = secret.withUnsafeMutableBytes { bytes in
                bytes.initializeMemory(as: UInt8.self, repeating: 0)
            }
            throw StudioWindowsSMBProfileTokenError.generationFailed(status)
        }

        let digest = SHA256.hash(data: Data(secret))
        let fingerprint = digest.prefix(8).map { String(format: "%02X", $0) }.joined()
        let createdAt = Date()
        records[profileID] = TokenRecord(
            secret: secret,
            fingerprint: fingerprint,
            createdAt: createdAt
        )
        let presentation = StudioWindowsSMBProfileTokenPresentation(
            profileID: profileID,
            fingerprint: fingerprint,
            createdAt: createdAt,
            consumedAt: nil
        )
        presentations[profileID] = presentation
        return presentation
    }

    private func remove(profileID: UUID) {
        if var record = records.removeValue(forKey: profileID) {
            record.zeroize()
        }
        presentations.removeValue(forKey: profileID)
    }
}
