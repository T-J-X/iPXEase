import Foundation

/// The deliberately small, versioned contract shared by the macOS SMB broker
/// and the WinPE bootstrap client.
///
/// This is a protocol boundary, not an implementation detail. Keeping the
/// route, header names, associated-data bytes, and credential framing here
/// prevents a host-side change from silently desynchronising the WinPE client.
public enum WindowsSMBWireContract {
    public static let protocolVersion: UInt8 = 1
    public static let brokerRoutePrefix = "/v1/windows-smb-handoff/"
    public static let tokenHeader = "X-PXEase-Token"
    public static let publicKeyByteCount = 32
    public static let handoffRequestContentLength = publicKeyByteCount
    public static let maximumPrincipalBytes = 128
    public static let maximumPasswordBytes = 256
    public static let maximumUNCBytes = 256

    public enum ContractError: Error, Equatable, Sendable {
        case invalidField(String)
        case malformedPayload
        case unsupportedVersion(UInt8)
    }

    public struct CredentialPayload: Equatable, Sendable {
        public let principal: String
        public let password: String
        public let unc: String

        public init(principal: String, password: String, unc: String) {
            self.principal = principal
            self.password = password
            self.unc = unc
        }
    }

    public static func brokerRoute(for sessionID: UUID) -> String {
        brokerRoutePrefix + sessionID.uuidString
    }

    /// Returns the one canonical UNC spelling used by both the macOS broker
    /// and the WinPE client. Keeping this construction in the wire contract
    /// prevents a Swift escape-sequence change from silently producing a
    /// different source identity.
    public static func unc(serverAddress: String, shareName: String) -> String {
        "\\\\\(serverAddress)\\\(shareName)"
    }

    public static func associatedData(
        sessionID: UUID,
        clientBinding: String,
        serverAddress: String,
        shareName: String
    ) -> Data {
        Data(
            "PXEase-Windows-SMB-v1\n\(sessionID.uuidString)\n\(clientBinding)\n\(serverAddress)\n\(shareName)".utf8
        )
    }

    public static func encodeCredentialPayload(
        principal: String,
        password: String,
        unc: String
    ) throws -> Data {
        try validateCredentialFields(principal: principal, password: password, unc: unc)
        let values = [principal, password, unc]

        var result = Data([protocolVersion])
        for value in values {
            let bytes = Data(value.utf8)
            guard bytes.count <= Int(UInt16.max) else {
                throw ContractError.invalidField("A credential field is too large.")
            }
            var length = UInt16(bytes.count).bigEndian
            withUnsafeBytes(of: &length) { result.append(contentsOf: $0) }
            result.append(bytes)
        }
        return result
    }

    public static func decodeCredentialPayload(_ data: Data) throws -> CredentialPayload {
        guard data.count >= 1, data[data.startIndex] == protocolVersion else {
            guard let version = data.first else { throw ContractError.malformedPayload }
            throw ContractError.unsupportedVersion(version)
        }

        var offset = 1
        let principal = try readField(
            from: data,
            offset: &offset,
            maximum: maximumPrincipalBytes
        )
        let password = try readField(
            from: data,
            offset: &offset,
            maximum: maximumPasswordBytes
        )
        let unc = try readField(
            from: data,
            offset: &offset,
            maximum: maximumUNCBytes
        )
        guard offset == data.count else { throw ContractError.malformedPayload }
        try validateCredentialFields(principal: principal, password: password, unc: unc)
        return CredentialPayload(principal: principal, password: password, unc: unc)
    }

    public static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        return zip(lhs, rhs).reduce(UInt8(0)) { partial, pair in
            partial | (pair.0 ^ pair.1)
        } == 0
    }

    private static func validateCredentialFields(
        principal: String,
        password: String,
        unc: String
    ) throws {
        guard isSafeToken(principal, maximumBytes: maximumPrincipalBytes) else {
            throw ContractError.invalidField("The credential principal is not canonical.")
        }
        guard !password.isEmpty,
              password.utf8.count <= maximumPasswordBytes,
              !password.unicodeScalars.contains(where: { scalar in
                  scalar == "\0" || scalar == "\r" || scalar == "\n"
              }) else {
            throw ContractError.invalidField("The credential password is invalid.")
        }
        guard unc.hasPrefix("\\\\"),
              unc.utf8.count <= maximumUNCBytes else {
            throw ContractError.invalidField("The credential UNC is not canonical.")
        }
    }

    private static func isSafeToken(_ value: String, maximumBytes: Int) -> Bool {
        value.utf8.count > 0 &&
            value.utf8.count <= maximumBytes &&
            value.unicodeScalars.allSatisfy { scalar in
                switch scalar.value {
                case 0x2D, 0x2E, 0x5F,
                     0x30...0x39,
                     0x41...0x5A,
                     0x61...0x7A:
                    return true
                default:
                    return false
                }
            }
    }

    private static func readField(
        from data: Data,
        offset: inout Int,
        maximum: Int
    ) throws -> String {
        guard offset + 2 <= data.count else { throw ContractError.malformedPayload }
        let length = (Int(data[offset]) << 8) | Int(data[offset + 1])
        offset += 2
        guard length > 0, length <= maximum, offset + length <= data.count else {
            throw ContractError.malformedPayload
        }
        let field = data.subdata(in: offset..<(offset + length))
        offset += length
        guard let value = String(data: field, encoding: .utf8), !value.isEmpty else {
            throw ContractError.malformedPayload
        }
        return value
    }
}
