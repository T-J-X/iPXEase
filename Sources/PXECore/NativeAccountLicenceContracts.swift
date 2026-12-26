import CoreFoundation
import Foundation

// Version 1 of the native account service licence response.
// JSON is current online data only. No local trial or signed offline authority.
public struct NativeAccountLicenceDTO: Codable, Sendable, Equatable {
    public enum Plan: String, Codable, Sendable { case trial, personal, pro, business }
    public enum State: String, Codable, Sendable {
        case paidProvisioning = "paid_provisioning", active
        case pastDueGrace = "past_due_grace", cancelScheduled = "cancel_scheduled"
        case expired, refunded, chargebackHold = "chargeback_hold", revoked
        case manualReview = "manual_review"
    }
    public struct Licence: Codable, Sendable, Equatable {
        public let id: String
        public let plan: Plan
        public let state: State
        public let maskedKey: String?
        public let expiresAt: String?
        public let maximumMajorVersion: Int?
        public let maxDevices: Int
        public let activeDevices: Int
        public let offlineAccess: Bool
        public let reconciledAt: String
    }
    public let version: Int
    public let licence: Licence
}

public struct NativeAccountActivationRequest: Codable, Sendable, Equatable {
    public struct Device: Codable, Sendable, Equatable {
        public let label: String
        public let platform: String
        public let architecture: String?
    }
    public let requestKey: String
    public let fingerprint: String
    public let device: Device

    public init(requestKey: String, fingerprint: String, label: String, architecture: String?) throws {
        let label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let architecture = architecture?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard NativeAccountLicenceWire.reference(requestKey, minimum: 16),
              !fingerprint.isEmpty, fingerprint.utf16.count <= 4_096,
              !fingerprint.contains("\r"), !fingerprint.contains("\n"), !fingerprint.contains("\0"),
              !label.isEmpty, label.utf16.count <= 255,
              architecture.map({ !$0.isEmpty && $0.utf16.count <= 64 }) ?? true else {
            throw NativeAccountError.invalidContract
        }
        self.requestKey = requestKey; self.fingerprint = fingerprint
        device = Device(label: label, platform: "macos", architecture: architecture)
    }

    public func encoded() throws -> Data {
        guard device.platform == "macos" else { throw NativeAccountError.invalidContract }
        let checked = try Self(requestKey: requestKey, fingerprint: fingerprint,
            label: device.label, architecture: device.architecture)
        // Explicit null architecture is required by the strict v1 activation schema.
        let object: [String: Any] = ["requestKey": checked.requestKey, "fingerprint": checked.fingerprint,
            "device": ["label": checked.device.label, "platform": "macos", "architecture": checked.device.architecture as Any? ?? NSNull()]]
        return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }
}

/// The certificate is deliberately unverified. This DTO grants no offline
/// access; a separately reviewed Keygen certificate verifier is still required.
public struct NativeAccountUnverifiedLease: Codable, Sendable, Equatable {
    public enum Algorithm: String, Codable, Sendable {
        case ed25519 = "base64+ed25519", ecdsaP256 = "base64+ecdsa-p256"
        case rsaPSS = "base64+rsa-pss-sha256", rsa = "base64+rsa-sha256"
    }
    public let certificate: String
    public let algorithm: Algorithm
    public let issuedAt: String
    public let expiresAt: String
    public let entitlementEndsAt: String
}

public enum NativeAccountActivationResult: Sendable, Equatable {
    case activated(deviceID: String, activatedAt: String, lease: NativeAccountUnverifiedLease?)
    case duplicate(deviceID: String)
    case limitReached, requestConflict
    case queued(retryAfterSeconds: Int?)
}

public enum NativeAccountLicenceWire {
    public static let maximumLicenceBytes = 65_536
    public static let maximumActivationBytes = 3_100_000

    public static func decodeLicence(_ bytes: Data) throws -> NativeAccountLicenceDTO {
        let object = try object(bytes, maximum: maximumLicenceBytes)
        try keys(object, ["version", "licence"])
        guard integer(object["version"]) == 1, let licence = object["licence"] as? [String: Any] else {
            throw NativeAccountError.invalidContract
        }
        try keys(licence, ["id", "plan", "state", "maskedKey", "expiresAt", "maximumMajorVersion",
            "maxDevices", "activeDevices", "offlineAccess", "reconciledAt"])
        guard reference(licence["id"] as? String ?? ""),
              NativeAccountLicenceDTO.Plan(rawValue: licence["plan"] as? String ?? "") != nil,
              NativeAccountLicenceDTO.State(rawValue: licence["state"] as? String ?? "") != nil,
              nullableString(licence["maskedKey"], maximum: 128), nullableTimestamp(licence["expiresAt"]),
              isNull(licence["maximumMajorVersion"]) || (integer(licence["maximumMajorVersion"]) ?? 0) > 0,
              (integer(licence["maxDevices"]) ?? 0) > 0,
              (integer(licence["activeDevices"]) ?? -1) >= 0,
              let offline = licence["offlineAccess"] as? NSNumber,
              CFGetTypeID(offline) == CFBooleanGetTypeID(), timestamp(licence["reconciledAt"] as? String ?? "") else {
            throw NativeAccountError.invalidContract
        }
        // Decode the same object that passed validation. Re-parsing the original
        // bytes can select a different value for a duplicate JSON member.
        do {
            let validated = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
            return try JSONDecoder().decode(NativeAccountLicenceDTO.self, from: validated)
        }
        catch { throw NativeAccountError.invalidContract }
    }

    public static func decodeActivation(_ bytes: Data) throws -> NativeAccountActivationResult {
        let object = try object(bytes, maximum: maximumActivationBytes)
        switch object["status"] as? String {
        case "activated":
            try keys(object, ["status", "deviceId", "activatedAt", "lease"])
            guard let device = object["deviceId"] as? String, reference(device),
                  let activatedAt = object["activatedAt"] as? String, timestamp(activatedAt) else {
                throw NativeAccountError.invalidContract
            }
            var lease: NativeAccountUnverifiedLease?
            if !isNull(object["lease"]) {
                guard let raw = object["lease"] as? [String: Any] else { throw NativeAccountError.invalidContract }
                try keys(raw, ["certificate", "algorithm", "issuedAt", "expiresAt", "entitlementEndsAt"])
                guard let certificate = raw["certificate"] as? String, !certificate.isEmpty, certificate.utf16.count <= 1_000_000,
                      NativeAccountUnverifiedLease.Algorithm(rawValue: raw["algorithm"] as? String ?? "") != nil,
                      ["issuedAt", "expiresAt", "entitlementEndsAt"].allSatisfy({ timestamp(raw[$0] as? String ?? "") }) else {
                    throw NativeAccountError.invalidContract
                }
                do {
                    lease = try JSONDecoder().decode(NativeAccountUnverifiedLease.self,
                        from: JSONSerialization.data(withJSONObject: raw))
                } catch { throw NativeAccountError.invalidContract }
            }
            return .activated(deviceID: device, activatedAt: activatedAt, lease: lease)
        case "duplicate":
            try keys(object, ["status", "deviceId"])
            guard let device = object["deviceId"] as? String, reference(device) else { throw NativeAccountError.invalidContract }
            return .duplicate(deviceID: device)
        case "limit_reached": try keys(object, ["status"]); return .limitReached
        case "request_conflict": try keys(object, ["status"]); return .requestConflict
        case "queued":
            try keys(object, ["status", "retryAfterSeconds"])
            if isNull(object["retryAfterSeconds"]) { return .queued(retryAfterSeconds: nil) }
            guard let retry = integer(object["retryAfterSeconds"]), retry >= 0 else { throw NativeAccountError.invalidContract }
            return .queued(retryAfterSeconds: retry)
        default: throw NativeAccountError.invalidContract
        }
    }

    static func object(_ bytes: Data, maximum: Int) throws -> [String: Any] {
        guard !bytes.isEmpty, bytes.count <= maximum else { throw NativeAccountError.responseTooLarge }
        do {
            guard let object = try JSONSerialization.jsonObject(with: bytes) as? [String: Any] else { throw NativeAccountError.invalidContract }
            return object
        } catch { throw NativeAccountError.invalidContract }
    }
    static func keys(_ object: [String: Any], _ expected: Set<String>) throws {
        guard Set(object.keys) == expected else { throw NativeAccountError.invalidContract }
    }
    public static func reference(_ value: String, minimum: Int = 1) -> Bool {
        (minimum...255).contains(value.utf16.count) && value.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || [45, 46, 58, 95].contains($0)
        }
    }
    static func integer(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              number.doubleValue.isFinite, number.doubleValue.rounded() == number.doubleValue,
              number.doubleValue >= 0, number.doubleValue < Double(Int.max) else { return nil }
        return number.intValue
    }
    static func isNull(_ value: Any?) -> Bool { value is NSNull }
    static func nullableString(_ value: Any?, maximum: Int) -> Bool {
        isNull(value) || (value as? String).map({ $0.utf16.count <= maximum }) == true
    }
    static func nullableTimestamp(_ value: Any?) -> Bool { isNull(value) || (value as? String).map(timestamp) == true }
    static func timestamp(_ value: String) -> Bool {
        guard value.utf8.count <= 128,
              value.range(of: #"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})$"#, options: .regularExpression) != nil else { return false }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if formatter.date(from: value) != nil { return true }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value) != nil
    }
}
