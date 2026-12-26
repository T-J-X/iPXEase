import Foundation
import Testing
@testable import PXECore

@Suite("Native account public configuration and authoritative contracts")
struct NativeAccountFoundationTests {
    @Test("configuration never infers live origin, endpoint or callback")
    func configurationRejectsUnsafeURLs() throws {
        for origin in ["http://accounts.example.test", "https://user@accounts.example.test", "https://accounts.example.test/path", "https://accounts.example.test?mode=live"] {
            #expect(throws: NativeAccountError.invalidConfiguration) { try accountConfiguration(origin: URL(string: origin)!) }
        }
        #expect(throws: NativeAccountError.invalidConfiguration) {
            try accountConfiguration(tokenEndpoint: URL(string: "https://other.example.test/token")!)
        }
        #expect(throws: NativeAccountError.invalidConfiguration) {
            try accountConfiguration(redirect: URL(string: "unregistered-app://callback")!)
        }
        #expect(throws: NativeAccountError.invalidConfiguration) {
            try accountConfiguration(scopes: ["licence:read", "openid"])
        }
    }

    @Test("public identity binds environment, exact callback, scopes and storage")
    func configurationIdentityPinsInputs() throws {
        let original = try accountConfiguration()
        #expect(original.identity != (try accountConfiguration(environment: "other")).identity)
        #expect(original.identity != (try accountConfiguration(redirect: URL(string: "https://callback.example.test/other")!)).identity)
        #expect(original.identity != (try accountConfiguration(scopes: ["licence:read"])).identity)
        #expect(original.identity != (try accountConfiguration(service: "different.approved.namespace")).identity)
        #expect(!original.permitsRequest(URL(string: "https://accounts.example.test:444/api/native/v1/licence")!))
    }

    @Test("S256 challenge and exchange match the RFC7636 published vector")
    func pkcePublishedVector() throws {
        let configuration = try accountConfiguration()
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        let tail = try #require(Data(base64Encoded: verifier.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/") + "="))
        let intent = try NativeAccountAuthorization(configuration: configuration,
            randomBytes: Data(repeating: 7, count: 32) + tail, now: accountNow)
        let query = try #require(URLComponents(url: intent.authorizationURL, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(query.first(where: { $0.name == "code_challenge" })?.value == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        #expect(query.first(where: { $0.name == "code_challenge_method" })?.value == "S256")
        #expect(query.first(where: { $0.name == "response_type" })?.value == "code")
        let body = try intent.exchangeBody(code: "opaque code+&", configuration: configuration)
        let fields = String(decoding: body, as: UTF8.self)
        #expect(fields.contains("code_verifier=" + verifier))
        #expect(fields.contains("code=opaque%20code%2B%26"))
        #expect(!fields.contains("client_secret"))
    }

    @Test("callback rejects duplicate state, wrong exact path, fragment and stale clock")
    func callbackAdmission() throws {
        let configuration = try accountConfiguration()
        let intent = try NativeAccountAuthorization(configuration: configuration,
            randomBytes: Data(repeating: 42, count: 64), now: accountNow)
        let callback = try accountCallback(intent, configuration: configuration)
        #expect(try intent.code(from: callback, configuration: configuration, now: accountNow) == "one-use-code")
        var invalid = URLComponents(url: callback, resolvingAgainstBaseURL: false)!
        invalid.queryItems!.append(.init(name: "state", value: "duplicate"))
        #expect(throws: NativeAccountError.invalidCallback) { try intent.code(from: invalid.url!, configuration: configuration, now: accountNow) }
        invalid = URLComponents(url: callback, resolvingAgainstBaseURL: false)!
        invalid.path += "/"
        #expect(throws: NativeAccountError.invalidCallback) { try intent.code(from: invalid.url!, configuration: configuration, now: accountNow) }
        invalid = URLComponents(url: callback, resolvingAgainstBaseURL: false)!
        invalid.fragment = "code=forged"
        #expect(throws: NativeAccountError.invalidCallback) { try intent.code(from: invalid.url!, configuration: configuration, now: accountNow) }
        #expect(throws: NativeAccountError.invalidCallback) { try intent.code(from: callback, configuration: configuration, now: intent.expiresAt) }
        #expect(throws: NativeAccountError.invalidCallback) { try intent.code(from: callback, configuration: configuration, now: accountNow.addingTimeInterval(-1)) }
    }

    @Test("callback binds returned issuer and mutually exclusive code/error")
    func callbackIssuerAndError() throws {
        let configuration = try accountConfiguration()
        let intent = try NativeAccountAuthorization(configuration: configuration, randomBytes: Data(repeating: 9, count: 64), now: accountNow)
        var callback = URLComponents(url: try accountCallback(intent, configuration: configuration), resolvingAgainstBaseURL: false)!
        callback.queryItems!.append(.init(name: "iss", value: "https://wrong.example.test"))
        #expect(throws: NativeAccountError.invalidCallback) { try intent.code(from: callback.url!, configuration: configuration, now: accountNow) }
        callback.queryItems = callback.queryItems!.filter { $0.name == "state" }
        callback.queryItems!.append(.init(name: "error", value: "access_denied"))
        #expect(throws: NativeAccountError.cancelled) { try intent.code(from: callback.url!, configuration: configuration, now: accountNow) }
        callback.queryItems!.append(.init(name: "code", value: "unexpected"))
        #expect(throws: NativeAccountError.invalidCallback) { try intent.code(from: callback.url!, configuration: configuration, now: accountNow) }
    }

    @Test("all nine native licence states retain their exact v1 meaning", arguments: [
        "paid_provisioning", "active", "past_due_grace", "cancel_scheduled", "expired", "refunded", "chargeback_hold", "revoked", "manual_review"
    ])
    func allLicenceStates(state: String) throws {
        let dto = try NativeAccountLicenceWire.decodeLicence(accountLicence(state: state))
        #expect(dto.version == 1); #expect(dto.licence.state.rawValue == state)
        #expect(dto.licence.offlineAccess)
    }

    @Test("strict licence decoding rejects unknown fields, versions and scalar types")
    func licenceStrictness() throws {
        let source = accountLicenceObject()
        let mutations: [([String: Any]) -> [String: Any]] = [
            { var v = $0; v["version"] = 2; return v },
            { var v = $0; v["identity"] = "unapproved"; return v },
            { var v = $0; v["licence"] = NSNull(); return v },
            { var v = $0; var l = v["licence"] as! [String: Any]; l["maxDevices"] = true; v["licence"] = l; return v },
            { var v = $0; var l = v["licence"] as! [String: Any]; l["activeDevices"] = -1; v["licence"] = l; return v },
            { var v = $0; var l = v["licence"] as! [String: Any]; l["offlineAccess"] = 1; v["licence"] = l; return v },
            { var v = $0; var l = v["licence"] as! [String: Any]; l.removeValue(forKey: "maskedKey"); v["licence"] = l; return v }
        ]
        for mutate in mutations {
            let bytes = try JSONSerialization.data(withJSONObject: mutate(source))
            #expect(throws: NativeAccountError.invalidContract) { try NativeAccountLicenceWire.decodeLicence(bytes) }
        }
    }

    @Test("duplicate licence fields return the values selected for validation", arguments: [
        "state", "escapedState", "offlineAccess", "maximumMajorVersion", "maskedKey"
    ], [false, true])
    func duplicateLicenceSelectedValues(field: String, reversed: Bool) throws {
        let key = field == "escapedState" ? "state" : field
        let values: [String: (String, String)] = [
            "state": (#""active""#, #""revoked""#),
            "offlineAccess": ("true", "false"),
            "maximumMajorVersion": ("1", "null"),
            "maskedKey": ("null", #""masked-ending""#)
        ]
        let pair = try #require(values[key])
        let secondKey = field == "escapedState" ? #"sta\u0074e"# : key
        let first = "\"\(key)\":\(pair.0)", second = "\"\(secondKey)\":\(pair.1)"
        let duplicate = reversed ? second + "," + first : first + "," + second
        let bytes = Data(accountDuplicateLicenceFixture.replacingOccurrences(of: first, with: duplicate).utf8)
        // Foundation's validation representation is authoritative; do not
        // assume that every JSON parser chooses the first or last duplicate.
        let object = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        let selected = try #require(object["licence"] as? [String: Any])
        let dto = try NativeAccountLicenceWire.decodeLicence(bytes)
        switch key {
        case "state": #expect(dto.licence.state.rawValue == selected["state"] as? String)
        case "offlineAccess": #expect(dto.licence.offlineAccess == selected["offlineAccess"] as? Bool)
        case "maximumMajorVersion": #expect(dto.licence.maximumMajorVersion == (selected["maximumMajorVersion"] as? NSNumber)?.intValue)
        default: #expect(dto.licence.maskedKey == selected["maskedKey"] as? String)
        }
    }

    @Test("duplicate numeric fields cannot bypass the validated licence bounds", arguments: [
        "version", "maxDevices", "activeDevices", "maximumMajorVersion"
    ], [false, true])
    func duplicateLicenceNumericBounds(field: String, invalidFirst: Bool) throws {
        let values: [String: (Int, Int)] = [
            "version": (1, 2), "maxDevices": (2, 0),
            "activeDevices": (1, -1), "maximumMajorVersion": (1, 0)
        ]
        let pair = try #require(values[field])
        let valid = "\"\(field)\":\(pair.0)", invalid = "\"\(field)\":\(pair.1)"
        let duplicate = invalidFirst ? invalid + "," + valid : valid + "," + invalid
        let bytes = Data(accountDuplicateLicenceFixture.replacingOccurrences(of: valid, with: duplicate).utf8)
        let object = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        let licence = try #require(object["licence"] as? [String: Any])
        let owner = field == "version" ? object : licence
        let selectedNumber = try #require(owner[field] as? NSNumber)
        let selected = selectedNumber.intValue
        let meetsContract = field == "version" ? selected == 1 : field == "activeDevices" ? selected >= 0 : selected > 0
        if !meetsContract {
            #expect(throws: NativeAccountError.invalidContract) { try NativeAccountLicenceWire.decodeLicence(bytes) }
            return
        }
        let dto = try NativeAccountLicenceWire.decodeLicence(bytes)
        #expect(dto.version == 1)
        #expect(dto.licence.maxDevices > 0 && dto.licence.activeDevices >= 0)
        #expect(dto.licence.maximumMajorVersion.map { $0 > 0 } ?? true)
        switch field {
        case "version": #expect(dto.version == selected)
        case "maxDevices": #expect(dto.licence.maxDevices == selected)
        case "activeDevices": #expect(dto.licence.activeDevices == selected)
        default: #expect(dto.licence.maximumMajorVersion == selected)
        }
    }

    @Test("duplicate root licence objects cannot change the validated state", arguments: [false, true])
    func duplicateRootLicence(reversed: Bool) throws {
        let active = try JSONSerialization.data(withJSONObject: accountLicenceObject(state: "active")["licence"]!)
        let revoked = try JSONSerialization.data(withJSONObject: accountLicenceObject(state: "revoked")["licence"]!)
        let first = String(decoding: reversed ? revoked : active, as: UTF8.self)
        let second = String(decoding: reversed ? active : revoked, as: UTF8.self)
        // Construct raw duplicate members; serializing a dictionary would erase
        // the ambiguity this regression needs to exercise.
        let bytes = Data("{\"version\":1,\"licence\":\(first),\"licence\":\(second)}".utf8)
        let object = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        let selected = try #require(object["licence"] as? [String: Any])
        let dto = try NativeAccountLicenceWire.decodeLicence(bytes)
        #expect(dto.licence.state.rawValue == selected["state"] as? String)
    }

    @Test("activation outcomes never manufacture a lease for duplicate or queued")
    func activationOutcomes() throws {
        let result = try NativeAccountLicenceWire.decodeActivation(Data(#"{"status":"activated","deviceId":"device:1","activatedAt":"2026-10-01T00:00:00Z","lease":null}"#.utf8))
        #expect(result == .activated(deviceID: "device:1", activatedAt: "2026-10-01T00:00:00Z", lease: nil))
        #expect(try NativeAccountLicenceWire.decodeActivation(Data(#"{"status":"duplicate","deviceId":"device:1"}"#.utf8)) == .duplicate(deviceID: "device:1"))
        #expect(try NativeAccountLicenceWire.decodeActivation(Data(#"{"status":"queued","retryAfterSeconds":null}"#.utf8)) == .queued(retryAfterSeconds: nil))
        #expect(try NativeAccountLicenceWire.decodeActivation(Data(#"{"status":"limit_reached"}"#.utf8)) == .limitReached)
        #expect(try NativeAccountLicenceWire.decodeActivation(Data(#"{"status":"request_conflict"}"#.utf8)) == .requestConflict)
        #expect(throws: NativeAccountError.invalidContract) {
            try NativeAccountLicenceWire.decodeActivation(Data(#"{"status":"duplicate","deviceId":"device:1","lease":null}"#.utf8))
        }
    }

    @Test("activated certificate bytes remain explicitly unverified")
    func unverifiedCertificateContract() throws {
        let bytes = Data(#"{"status":"activated","deviceId":"device:1","activatedAt":"2026-10-01T00:00:00Z","lease":{"certificate":"unverified-material","algorithm":"base64+ed25519","issuedAt":"2026-10-01T00:00:00Z","expiresAt":"2026-10-02T00:00:00Z","entitlementEndsAt":"2026-10-03T00:00:00Z"}}"#.utf8)
        let result = try NativeAccountLicenceWire.decodeActivation(bytes)
        guard case .activated(_, _, let lease) = result else { Issue.record("Wrong activation outcome"); return }
        #expect(lease?.algorithm == .ed25519)
        #expect(lease?.certificate == "unverified-material")
    }

    @Test("activation request preserves idempotency and uses the v1 null and trim rules")
    func activationRequest() throws {
        let request = try NativeAccountActivationRequest(requestKey: "request-key-123456", fingerprint: "existing-device-fingerprint",
            label: "  This Mac  ", architecture: nil)
        let object = try #require(JSONSerialization.jsonObject(with: request.encoded()) as? [String: Any])
        #expect(object["requestKey"] as? String == "request-key-123456")
        let device = try #require(object["device"] as? [String: Any])
        #expect(device["architecture"] is NSNull); #expect(device["label"] as? String == "This Mac")
        #expect(throws: NativeAccountError.invalidContract) {
            try NativeAccountActivationRequest(requestKey: "short", fingerprint: "bad\n", label: "Mac", architecture: nil)
        }
    }

    @Test("bounded credential lifetimes reject clock rollback and pending rotation")
    func credentialBoundaries() throws {
        let configuration = try accountConfiguration()
        let session = try NativeAccountSession(configuration: configuration, accessToken: "fixture-access", refreshToken: "fixture-refresh",
            scopes: configuration.scopes, receivedAt: accountNow, expiresIn: 300)
        #expect(session.permitsAccess(at: accountNow))
        #expect(!session.permitsAccess(at: accountNow.addingTimeInterval(-1)))
        #expect(!session.permitsAccess(at: session.accessExpiresAt))
        #expect(!session.permitsRefresh(at: session.refreshExpiresAt))
        let pending = session.markingRotationPending()
        #expect(!pending.permitsAccess(at: accountNow)); #expect(!pending.permitsRefresh(at: accountNow))
        #expect(pending.refreshExpiresAt == session.refreshExpiresAt)
        #expect(String(reflecting: session) == "NativeAccountSession(redacted)")
        #expect(throws: NativeAccountError.invalidContract) {
            try NativeAccountSession(configuration: configuration, accessToken: "bad\r\nheader", refreshToken: nil,
                scopes: configuration.scopes, receivedAt: accountNow, expiresIn: 300)
        }
    }
}

private let accountDuplicateLicenceFixture = #"{"version":1,"licence":{"id":"licence:1","plan":"personal","state":"active","maskedKey":null,"expiresAt":null,"maximumMajorVersion":1,"maxDevices":2,"activeDevices":1,"offlineAccess":true,"reconciledAt":"2026-10-01T00:00:00Z"}}"#
private let accountNow = Date(timeIntervalSince1970: 1_790_812_800)
private func accountConfiguration(origin: URL = URL(string: "https://accounts.example.test")!,
    tokenEndpoint: URL = URL(string: "https://accounts.example.test/oauth/token")!,
    redirect: URL = URL(string: "https://callback.example.test/approved/native")!,
    scopes: Set<String> = ["licence:read", "licence:activate", "offline_access"],
    environment: String = "fixture-sandbox", service: String = "fixture.approved.account") throws -> NativeAccountConfiguration {
    try .init(origin: origin, issuer: URL(string: "https://accounts.example.test")!,
        resource: URL(string: "https://accounts.example.test/api/native/v1")!,
        authorizationEndpoint: URL(string: "https://accounts.example.test/oauth/authorize")!,
        tokenEndpoint: tokenEndpoint, revocationEndpoint: nil, redirectURI: redirect,
        clientID: "fixture-public-client", environmentID: environment, scopes: scopes,
        maximumAccessLifetime: 3_600, maximumRefreshLifetime: 86_400, authorizationLifetime: 300,
        requestTimeout: 10, credentialService: service, credentialAccount: "fixture-configured-owner")
}
private func accountCallback(_ authorization: NativeAccountAuthorization, configuration: NativeAccountConfiguration) throws -> URL {
    let items = try #require(URLComponents(url: authorization.authorizationURL, resolvingAgainstBaseURL: false)?.queryItems)
    let state = try #require(items.first(where: { $0.name == "state" })?.value)
    var callback = URLComponents(url: configuration.redirectURI, resolvingAgainstBaseURL: false)!
    callback.queryItems = [.init(name: "state", value: state), .init(name: "code", value: "one-use-code")]
    return try #require(callback.url)
}
private func accountLicenceObject(state: String = "active") -> [String: Any] {
    ["version": 1, "licence": ["id": "licence:1", "plan": "personal", "state": state,
        "maskedKey": NSNull(), "expiresAt": NSNull(), "maximumMajorVersion": 1,
        "maxDevices": 2, "activeDevices": 1, "offlineAccess": true, "reconciledAt": "2026-10-01T00:00:00Z"]]
}
private func accountLicence(state: String) throws -> Data { try JSONSerialization.data(withJSONObject: accountLicenceObject(state: state)) }
