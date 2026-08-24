import Foundation

/// Normalizes the stable fields emitted by `smbutil statshares -f json`.
///
/// Apple has represented negotiated algorithms as both strings and numeric
/// identifiers across macOS releases. Keep the platform-shape adaptation in
/// one place while remaining fail-closed: support/capability fields alone do
/// not qualify an active session.
struct WindowsSMBNegotiatedSecurityEvidence: Equatable, Sendable {
    let usesSMB2Or3: Bool
    let signingActive: Bool
    let encryptionActive: Bool

    var isQualified: Bool {
        usesSMB2Or3 && signingActive && encryptionActive
    }

    static func assess(_ object: Any) -> Self {
        let usesSMB2Or3 = values(
            namedAnyOf: ["SMB_VERSION", "SMB_DIALECT", "SMB_NEGOTIATE_DIALECT"],
            in: object
        ).contains(where: isSMB2Or3Dialect)

        let signingActive = values(
            namedAnyOf: ["SIGNING_ON", "SIGNING_REQUIRED", "CLIENT_REQUIRES_SIGNING"],
            in: object
        ).contains(where: enabledFlag)
            || values(named: "SMB_CURR_SIGN_ALGORITHM", in: object)
                .contains(where: activeAlgorithm)

        let encryptionActive = values(
            named: "ENCRYPTION_REQUIRED",
            in: object
        ).contains(where: enabledFlag)
            || values(named: "SMB_CURR_ENCRYPT_ALGORITHM", in: object)
                .contains(where: activeAlgorithm)

        return Self(
            usesSMB2Or3: usesSMB2Or3,
            signingActive: signingActive,
            encryptionActive: encryptionActive
        )
    }

    private static func isSMB2Or3Dialect(_ value: Any) -> Bool {
        if let number = value as? NSNumber {
            return [0x0202, 0x0210, 0x0300, 0x0302, 0x0311].contains(number.intValue)
        }
        guard let string = value as? String else { return false }
        let normalized = string
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        if normalized.hasPrefix("SMB_2") || normalized.hasPrefix("SMB_3") {
            return true
        }
        if normalized.hasPrefix("0X"),
           let dialect = Int(normalized.dropFirst(2), radix: 16) {
            return [0x0202, 0x0210, 0x0300, 0x0302, 0x0311].contains(dialect)
        }
        return false
    }

    private static func enabledFlag(_ value: Any) -> Bool {
        if let number = value as? NSNumber { return number.intValue != 0 }
        guard let string = value as? String else { return false }
        return ["1", "YES", "TRUE", "ON", "ENABLED", "REQUIRED"]
            .contains(string.trimmingCharacters(in: .whitespacesAndNewlines).uppercased())
    }

    private static func activeAlgorithm(_ value: Any) -> Bool {
        if let number = value as? NSNumber { return number.intValue != 0 }
        guard let string = value as? String else { return false }
        let normalized = string
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        return !normalized.isEmpty
            && !["0", "NONE", "OFF", "FALSE", "DISABLED", "UNKNOWN", "NOT_SUPPORTED"]
                .contains(normalized)
    }

    private static func values(namedAnyOf names: [String], in object: Any) -> [Any] {
        names.flatMap { values(named: $0, in: object) }
    }

    private static func values(named name: String, in object: Any) -> [Any] {
        if let dictionary = object as? [String: Any] {
            var matches = dictionary.compactMap { key, value in
                key.caseInsensitiveCompare(name) == .orderedSame ? value : nil
            }
            for value in dictionary.values {
                matches.append(contentsOf: values(named: name, in: value))
            }
            return matches
        }
        if let array = object as? [Any] {
            return array.flatMap { values(named: name, in: $0) }
        }
        return []
    }
}
