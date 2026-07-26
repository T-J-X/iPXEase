import Foundation

enum StudioServerPhase: String, Sendable {
    case offline
    case starting
    case online
    case stopping
    case degraded

    var title: String {
        switch self {
        case .offline: "Offline"
        case .starting: "Starting"
        case .online: "Online"
        case .stopping: "Stopping"
        case .degraded: "Needs attention"
        }
    }

    var symbol: String {
        switch self {
        case .offline: "circle"
        case .starting: "ellipsis.circle.fill"
        case .online: "dot.radiowaves.left.and.right"
        case .stopping: "stop.circle.fill"
        case .degraded: "exclamationmark.octagon.fill"
        }
    }
}

enum StudioImageFamily: String, CaseIterable, Sendable {
    case ubuntu = "Ubuntu"
    case debian = "Debian"
    case fedora = "Fedora"
    case arch = "Arch Linux"
    case windows = "Windows"
    case custom = "Custom"

    var symbol: String {
        switch self {
        case .ubuntu: "circle.hexagongrid.fill"
        case .debian: "hurricane"
        case .fedora: "f.circle.fill"
        case .arch: "triangle.fill"
        case .windows: "rectangle.split.2x2.fill"
        case .custom: "shippingbox.fill"
        }
    }
}

enum StudioImageReadiness: String, Sendable {
    case ready = "Ready"
    case actionRequired = "Action required"
    case importing = "Importing"
    case unsupported = "Unsupported"

    var symbol: String {
        switch self {
        case .ready: "checkmark.seal.fill"
        case .actionRequired: "exclamationmark.triangle.fill"
        case .importing: "arrow.trianglehead.2.clockwise.rotate.90"
        case .unsupported: "nosign"
        }
    }
}

struct StudioBootImage: Identifiable, Hashable, Sendable {
    let id: UUID
    var name: String
    var release: String
    var family: StudioImageFamily
    var architecture: String
    var sizeBytes: Int64
    var readiness: StudioImageReadiness
    var secureBoot: Bool
    var firmwareModes: [String] = []
    var checksum: String
    var importedAt: Date
    var note: String?

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
    }

    var firmwareSummary: String {
        if !firmwareModes.isEmpty { return firmwareModes.joined(separator: " + ") }
        return secureBoot ? "UEFI + Secure Boot" : "Firmware not declared"
    }
}

struct StudioBootProfile: Identifiable, Hashable, Sendable {
    let id: UUID
    var name: String
    var subtitle: String
    var imageID: UUID?
    var isEnabled: Bool
    var isDefault: Bool
    var timeoutSeconds: Int
    var firmware: String
}

enum StudioSessionStage: String, Sendable {
    case discovering = "Discovering"
    case chainloading = "Chainloading iPXE"
    case menu = "Boot menu"
    case transferring = "Transferring"
    case installer = "Installer started"
    case complete = "Complete"
    case failed = "Failed"

    var symbol: String {
        switch self {
        case .discovering: "dot.radiowaves.left.and.right"
        case .chainloading: "link"
        case .menu: "list.bullet.rectangle"
        case .transferring: "arrow.down.circle.fill"
        case .installer: "sparkles.rectangle.stack"
        case .complete: "checkmark.circle.fill"
        case .failed: "xmark.octagon.fill"
        }
    }
}

struct StudioClientSession: Identifiable, Hashable, Sendable {
    let id: UUID
    var deviceName: String
    var manufacturer: String
    var macAddress: String
    var ipAddress: String
    var firmware: String
    var architecture: String
    var imageName: String
    var stage: StudioSessionStage
    var progress: Double
    var bytesPerSecond: Double
    var bytesTransferred: Int64 = 0
    var startedAt: Date
    var lastSeen: Date
    var events: [StudioSessionEvent] = []

    var formattedRate: String {
        ByteCountFormatter.string(fromByteCount: Int64(bytesPerSecond), countStyle: .file) + "/s"
    }
}

struct StudioSessionEvent: Identifiable, Hashable, Sendable {
    let id: UUID
    let date: Date
    let stage: StudioSessionStage
    let message: String
}

enum StudioServiceKind: String, CaseIterable, Sendable {
    case proxyDHCP = "ProxyDHCP"
    case tftp = "TFTP"
    case http = "HTTP"
    case smb = "Windows SMB"

    func endpoint(httpPort: Int = 8080) -> String {
        switch self {
        case .proxyDHCP: "UDP 67 / 4011"
        case .tftp: "UDP 69"
        case .http: "TCP \(httpPort)"
        case .smb: "On demand"
        }
    }

    var symbol: String {
        switch self {
        case .proxyDHCP: "point.3.connected.trianglepath.dotted"
        case .tftp: "arrow.down.to.line"
        case .http: "globe"
        case .smb: "folder.badge.gearshape"
        }
    }
}

struct StudioServiceState: Identifiable, Hashable, Sendable {
    var id: StudioServiceKind { kind }
    let kind: StudioServiceKind
    var isHealthy: Bool
    var detail: String
}

struct StudioThroughputPoint: Identifiable, Hashable, Sendable {
    let id = UUID()
    let date: Date
    let megabytesPerSecond: Double
}

enum StudioActivityLevel: String, Sendable {
    case info = "Info"
    case success = "Success"
    case warning = "Warning"
    case error = "Error"
}

struct StudioActivityEvent: Identifiable, Hashable, Sendable {
    let id: UUID
    let date: Date
    let level: StudioActivityLevel
    let title: String
    let detail: String
    let symbol: String
}

enum StudioDiagnosticStatus: String, Sendable {
    case passed = "Passed"
    case warning = "Review"
    case failed = "Failed"
    case running = "Checking"

    var symbol: String {
        switch self {
        case .passed: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .failed: "xmark.octagon.fill"
        case .running: "clock.fill"
        }
    }

    var priority: Int {
        switch self {
        case .failed: 0
        case .warning: 1
        case .running: 2
        case .passed: 3
        }
    }
}

struct StudioDiagnosticCheck: Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var detail: String
    var remediation: String?
    var symbol: String
    var status: StudioDiagnosticStatus
}

struct StudioSnapshot: Sendable {
    var phase: StudioServerPhase
    var serverAddress: String
    var selectedInterface: String
    var interfaceLabel: String
    var images: [StudioBootImage]
    var profiles: [StudioBootProfile]
    var sessions: [StudioClientSession]
    var services: [StudioServiceState]
    var throughput: [StudioThroughputPoint]
    var activity: [StudioActivityEvent]
    var diagnostics: [StudioDiagnosticCheck]
    var authoritativeActiveWorkCount: Int = 0
    var libraryBytes: Int64
    var revision: Int

    var activeSessions: [StudioClientSession] {
        sessions.filter { ![.complete, .failed].contains($0.stage) }
    }

    static var empty: StudioSnapshot {
        StudioSnapshot(
            phase: .offline,
            serverAddress: "Not configured",
            selectedInterface: "—",
            interfaceLabel: "No wired interface selected",
            images: [],
            profiles: [],
            sessions: [],
            services: StudioServiceKind.allCases.map {
                StudioServiceState(kind: $0, isHealthy: false, detail: "Stopped")
            },
            throughput: [],
            activity: [],
            diagnostics: [],
            libraryBytes: 0,
            revision: 0
        )
    }

    static var demo: StudioSnapshot {
        let now = Date(timeIntervalSince1970: 1_769_299_200)
        let ubuntuID = UUID(uuidString: "20000000-0000-0000-0000-000000000001")!
        let windowsID = UUID(uuidString: "20000000-0000-0000-0000-000000000002")!
        let fedoraID = UUID(uuidString: "20000000-0000-0000-0000-000000000003")!

        let images = [
            StudioBootImage(
                id: ubuntuID,
                name: "Ubuntu Server",
                release: "26.04 LTS",
                family: .ubuntu,
                architecture: "x86-64",
                sizeBytes: 3_180_000_000,
                readiness: .ready,
                secureBoot: true,
                checksum: "9c42…a1f0",
                importedAt: now.addingTimeInterval(-86_400 * 4),
                note: nil
            ),
            StudioBootImage(
                id: windowsID,
                name: "Windows 11",
                release: "26H2",
                family: .windows,
                architecture: "x86-64",
                sizeBytes: 6_420_000_000,
                readiness: .ready,
                secureBoot: true,
                checksum: "4d18…7bc9",
                importedAt: now.addingTimeInterval(-86_400 * 2),
                note: "Interactive setup via WinPE"
            ),
            StudioBootImage(
                id: fedoraID,
                name: "Fedora Workstation",
                release: "43",
                family: .fedora,
                architecture: "x86-64",
                sizeBytes: 2_610_000_000,
                readiness: .actionRequired,
                secureBoot: true,
                checksum: "81a2…00e4",
                importedAt: now.addingTimeInterval(-7_200),
                note: "Confirm the detected mirror source before advertising."
            )
        ]

        let profiles = [
            StudioBootProfile(id: UUID(uuidString: "30000000-0000-0000-0000-000000000001")!, name: "Ubuntu Server", subtitle: "Automated network bootstrap", imageID: ubuntuID, isEnabled: true, isDefault: true, timeoutSeconds: 8, firmware: "BIOS + UEFI"),
            StudioBootProfile(id: UUID(uuidString: "30000000-0000-0000-0000-000000000002")!, name: "Windows 11 Setup", subtitle: "Interactive installer over WinPE", imageID: windowsID, isEnabled: true, isDefault: false, timeoutSeconds: 8, firmware: "UEFI + Secure Boot"),
            StudioBootProfile(id: UUID(uuidString: "30000000-0000-0000-0000-000000000003")!, name: "Local disk", subtitle: "Return control to the client", imageID: nil, isEnabled: true, isDefault: false, timeoutSeconds: 8, firmware: "All firmware")
        ]

        let sessions = [
            StudioClientSession(
                id: UUID(uuidString: "40000000-0000-0000-0000-000000000001")!, deviceName: "ASUS Zephyrus", manufacturer: "ASUSTeK",
                macAddress: "2C:F0:5D:8A:14:7E", ipAddress: "192.168.1.84", firmware: "UEFI",
                architecture: "x86-64", imageName: "Ubuntu Server 26.04", stage: .transferring,
                progress: 0.68, bytesPerSecond: 87_400_000, startedAt: now.addingTimeInterval(-94), lastSeen: now
            ),
            StudioClientSession(
                id: UUID(uuidString: "40000000-0000-0000-0000-000000000002")!, deviceName: "ThinkPad T14", manufacturer: "Lenovo",
                macAddress: "98:FA:9B:31:0C:52", ipAddress: "192.168.1.92", firmware: "UEFI Secure Boot",
                architecture: "x86-64", imageName: "Windows 11 26H2", stage: .menu,
                progress: 0.12, bytesPerSecond: 2_600_000, startedAt: now.addingTimeInterval(-31), lastSeen: now.addingTimeInterval(-2)
            )
        ]

        let throughput = (0..<30).map { index in
            let wave = sin(Double(index) * 0.48) * 13
            let lift = index > 16 ? 31.0 : 12.0
            return StudioThroughputPoint(
                date: now.addingTimeInterval(Double(index - 29) * 6),
                megabytesPerSecond: max(0, lift + wave + Double(index % 4) * 3.6)
            )
        }

        return StudioSnapshot(
            phase: .offline,
            serverAddress: "192.168.1.24",
            selectedInterface: "en7",
            interfaceLabel: "2.5 Gigabit Ethernet",
            images: images,
            profiles: profiles,
            sessions: sessions.map {
                var copy = $0
                copy.stage = .complete
                copy.progress = 1
                copy.bytesPerSecond = 0
                return copy
            },
            services: StudioServiceKind.allCases.map { StudioServiceState(kind: $0, isHealthy: false, detail: "Stopped") },
            throughput: throughput.map { StudioThroughputPoint(date: $0.date, megabytesPerSecond: 0) },
            activity: [
                StudioActivityEvent(id: UUID(uuidString: "50000000-0000-0000-0000-000000000001")!, date: now.addingTimeInterval(-540), level: .success, title: "Image verified", detail: "Windows 11 26H2 matched the signed WinPE recipe.", symbol: "checkmark.seal.fill"),
                StudioActivityEvent(id: UUID(uuidString: "50000000-0000-0000-0000-000000000002")!, date: now.addingTimeInterval(-1_940), level: .info, title: "Library indexed", detail: "3 boot images · 12.2 GB managed storage", symbol: "externaldrive.fill")
            ],
            diagnostics: [
                StudioDiagnosticCheck(id: "interface", title: "Wired interface", detail: "2.5 Gigabit Ethernet is connected at 2.5 Gbps.", remediation: nil, symbol: "cable.connector", status: .passed),
                StudioDiagnosticCheck(id: "router-dhcp", title: "Router DHCP", detail: "A DHCP authority was detected on 192.168.1.1. PXE Studio will use proxy mode.", remediation: nil, symbol: "network", status: .passed),
                StudioDiagnosticCheck(id: "helper", title: "Privileged helper", detail: "Approval is required before the first server start.", remediation: "Open System Settings when prompted and approve PXE Studio Helper.", symbol: "lock.shield", status: .warning),
                StudioDiagnosticCheck(id: "ports", title: "Service ports", detail: "UDP 67, 69, 4011 and TCP 8080 are available.", remediation: nil, symbol: "point.3.connected.trianglepath.dotted", status: .passed)
            ],
            libraryBytes: images.reduce(0) { $0 + $1.sizeBytes },
            revision: 1
        )
    }

    static func visualFixture(named name: String?) -> StudioSnapshot {
        var fixture = StudioSnapshot.demo

        switch name?.lowercased() {
        case "starting":
            fixture.phase = .starting
            fixture.services = StudioServiceKind.allCases.map {
                StudioServiceState(kind: $0, isHealthy: false, detail: $0 == .proxyDHCP ? "Checking interface and ports…" : "Waiting for dependency")
            }
        case "online", "active-client":
            fixture.phase = .online
            fixture.services = StudioServiceKind.allCases.map {
                StudioServiceState(kind: $0, isHealthy: $0 != .smb, detail: $0 == .smb ? "Ready on demand" : "Listening · \($0.endpoint())")
            }
            if !fixture.sessions.isEmpty {
                fixture.sessions[0].stage = .transferring
                fixture.sessions[0].progress = 0.68
                fixture.sessions[0].bytesPerSecond = 87_400_000
                fixture.sessions[0].bytesTransferred = 1_420_000_000
                fixture.sessions[0].events = [
                    StudioSessionEvent(id: UUID(uuidString: "60000000-0000-0000-0000-000000000001")!, date: Date(timeIntervalSince1970: 1_769_298_980), stage: .discovering, message: "Firmware requested network boot"),
                    StudioSessionEvent(id: UUID(uuidString: "60000000-0000-0000-0000-000000000002")!, date: Date(timeIntervalSince1970: 1_769_299_010), stage: .transferring, message: "Streaming Ubuntu boot assets")
                ]
            }
            fixture.throughput = (0..<30).map { index in
                StudioThroughputPoint(
                    date: Date(timeIntervalSince1970: 1_769_299_020 + Double(index * 6)),
                    megabytesPerSecond: 18 + Double((index * 7) % 29)
                )
            }
        case "degraded":
            fixture.phase = .degraded
            fixture.services = StudioServiceKind.allCases.map {
                StudioServiceState(
                    kind: $0,
                    isHealthy: $0 == .proxyDHCP || $0 == .tftp,
                    detail: $0 == .http ? "Failed · TCP 8080 is unavailable" : $0 == .smb ? "Unavailable while HTTP is degraded" : "Healthy"
                )
            }
            fixture.diagnostics.insert(
                StudioDiagnosticCheck(
                    id: "http-binding",
                    title: "HTTP boot service",
                    detail: "TCP 8080 could not be opened. Clients can chainload but cannot retrieve boot assets.",
                    remediation: "Close the process using TCP 8080, then run diagnostics again.",
                    symbol: "globe.badge.chevron.backward",
                    status: .failed
                ),
                at: 0
            )
        case "empty-library":
            fixture.images = []
            fixture.profiles = fixture.profiles.filter { $0.imageID == nil }
            fixture.libraryBytes = 0
        case "importing-image", "active-operation":
            if !fixture.images.isEmpty {
                fixture.images[0].readiness = .importing
                fixture.images[0].release = "Verifying…"
                fixture.images[0].note = "Checksum and recipe validation are in progress."
            }
            fixture.authoritativeActiveWorkCount = 1
        case "failed-operation":
            if !fixture.images.isEmpty {
                fixture.images[0].readiness = .unsupported
                fixture.images[0].note = "No bundled recipe matches this media. It will not be advertised to clients."
            }
        case "no-devices":
            fixture.sessions = []
        case "failed-client":
            if !fixture.sessions.isEmpty {
                fixture.sessions[0].stage = .failed
                fixture.sessions[0].progress = 0.34
                fixture.sessions[0].bytesPerSecond = 0
                fixture.sessions[0].events = [
                    StudioSessionEvent(id: UUID(uuidString: "60000000-0000-0000-0000-000000000003")!, date: Date(timeIntervalSince1970: 1_769_299_020), stage: .chainloading, message: "iPXE chainload completed"),
                    StudioSessionEvent(id: UUID(uuidString: "60000000-0000-0000-0000-000000000004")!, date: Date(timeIntervalSince1970: 1_769_299_050), stage: .failed, message: "Client could not retrieve the boot script")
                ]
            }
        case "diagnostics-passed":
            fixture.diagnostics = fixture.diagnostics.map {
                var check = $0
                check.status = .passed
                return check
            }
        case "diagnostics-blocked":
            if let helperIndex = fixture.diagnostics.firstIndex(where: { $0.id == "helper" }) {
                fixture.diagnostics[helperIndex].status = .failed
                fixture.diagnostics[helperIndex].detail = "The privileged helper is not approved, so service preflight cannot complete."
            }
        default:
            break
        }

        return fixture
    }
}

struct StudioServerConfiguration: Codable, Sendable, Equatable {
    var interfaceName: String
    var address: String
    var httpPort: Int
    var proxyModeOnly: Bool

    var fingerprint: String {
        "\(interfaceName)|\(address)|\(httpPort)|\(proxyModeOnly)"
    }
}
