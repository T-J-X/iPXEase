import AppKit
import SwiftUI

struct StudioSettingsView: View {
    @Environment(StudioAppModel.self) private var model
    @AppStorage("PXEStudio.hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @State private var automaticallyCheckForUpdates = false
    @State private var sendAnonymousDiagnostics = false
    @State private var updateChannel = "Stable"
    @State private var verboseLogging = false

    var body: some View {
        TabView {
            generalSettings
                .tabItem { Label("General", systemImage: "gearshape") }
            networkSettings
                .tabItem { Label("Network", systemImage: "network") }
            updateSettings
                .tabItem { Label("Updates", systemImage: "arrow.trianglehead.2.clockwise.rotate.90") }
            advancedSettings
                .tabItem { Label("Advanced", systemImage: "slider.horizontal.3") }
        }
        .padding(20)
    }

    private var generalSettings: some View {
        Form {
            Section("Managed library") {
                LabeledContent("Location") {
                    HStack {
                        Text(model.libraryLocation)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text("Managed by helper")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
                LabeledContent("Stored images") {
                    Text(ByteCountFormatter.string(fromByteCount: model.snapshot.libraryBytes, countStyle: .file))
                }
            }

            Section("App behavior") {
                Toggle("Show PXE Studio in the menu bar", isOn: binding(\.showMenuBarItem))
                Toggle("Share anonymous crash diagnostics", isOn: $sendAnonymousDiagnostics)
                    .disabled(true)
                Text("Closing the main window keeps the menu-bar service running. Quitting PXE Studio stops all listeners and temporary shares.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var networkSettings: some View {
        Form {
            Section("Server binding") {
                Picker("Interface", selection: interfaceSelection) {
                    if model.availableInterfaces.isEmpty {
                        Text("No active wired IPv4 interface").tag("")
                    }
                    ForEach(model.availableInterfaces) { interface in
                        Text(interface.menuTitle).tag(interface.name)
                    }
                }
                TextField("IPv4 address", text: binding(\.serverAddress))
                TextField("HTTP port", value: binding(\.httpPort), format: .number)
                Toggle("ProxyDHCP only", isOn: binding(\.proxyModeOnly))
                    .disabled(true)
            }

            Section {
                Label("Settings are locked while the PXE server is online.", systemImage: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .disabled(model.isOnline)
    }

    private var updateSettings: some View {
        Form {
            Section("Secure updates") {
                Toggle("Automatically check for updates", isOn: $automaticallyCheckForUpdates)
                    .disabled(true)
                Picker("Update channel", selection: $updateChannel) {
                    Text("Stable").tag("Stable")
                    Text("Preview").tag("Preview")
                }
                .disabled(true)
                LabeledContent("Current version", value: "0.1.0 (Prototype)")
                Button("Check for Updates…") {}
                    .disabled(true)
            }

            Section {
                Text("Update checks remain disabled until a production HTTPS appcast and EdDSA public key are configured. Active services must stop before the app and helper are replaced.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var advancedSettings: some View {
        Form {
            Section("Diagnostics") {
                Toggle("Verbose service logging", isOn: $verboseLogging)
                    .disabled(true)
                Button("Copy Diagnostic Summary") {
                    let checks = model.snapshot.diagnostics.map {
                        "[\($0.status.rawValue)] \($0.title): \($0.detail)"
                    }
                    let activity = model.snapshot.activity.map { "[Activity] \($0.title): \($0.detail)" }
                    let text = (checks + activity).joined(separator: "\n")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
            }

            Section("Onboarding") {
                Button("Show Setup Assistant Again") {
                    hasCompletedOnboarding = false
                    model.isShowingOnboarding = true
                }
            }

            Section("Service adapter") {
                LabeledContent("Current mode", value: model.serviceModeDescription)
                LabeledContent("Privileged helper", value: model.helperStatusTitle)
                StudioHelperApprovalControl()
                Text("The GUI never installs a helper or starts network listeners just by launching. Registration and server start are explicit actions.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if model.helperStatus == .enabled {
                    Button("Remove Privileged Helper", role: .destructive) {
                        model.unregisterHelper()
                    }
                    .disabled(!model.canUnregisterHelper)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func binding<Value>(_ keyPath: ReferenceWritableKeyPath<StudioAppModel, Value>) -> Binding<Value> {
        Binding(
            get: { model[keyPath: keyPath] },
            set: { model[keyPath: keyPath] = $0 }
        )
    }

    private var interfaceSelection: Binding<String> {
        Binding(
            get: { model.interfaceName },
            set: { model.selectNetworkInterface($0) }
        )
    }

}

struct StudioOnboardingView: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let completion: () -> Void

    @State private var step = 0
    private let steps = ["Welcome", "Storage", "Network", "Ready"]

    var body: some View {
        ZStack {
            StudioWorkspaceBackground()

            VStack(spacing: 0) {
                stepIndicator
                    .padding(.horizontal, 34)
                    .padding(.top, 28)

                Group {
                    switch step {
                    case 0: welcomeStep
                    case 1: storageStep
                    case 2: networkStep
                    default: readyStep
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
                .id(step)

                Divider()

                HStack {
                    if step > 0 {
                        Button("Back") { changeStep(to: step - 1) }
                    }
                    Spacer()
                    Text("Step \(step + 1) of \(steps.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(step == steps.count - 1 ? "Enter PXE Studio" : "Continue") {
                        if step == steps.count - 1 { completion() }
                        else { changeStep(to: step + 1) }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(StudioPalette.indigo)
                    .keyboardShortcut(.defaultAction)
                    .disabled(step == 2 && !model.canCompleteNetworkOnboarding)
                }
                .padding(22)
            }
        }
        .frame(width: 780, height: 610)
        .interactiveDismissDisabled()
        .accessibilityElement(children: .contain)
    }

    private var stepIndicator: some View {
        HStack(spacing: 8) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, title in
                HStack(spacing: 7) {
                    ZStack {
                        Circle()
                            .fill(index <= step ? StudioPalette.indigo : Color.secondary.opacity(0.14))
                        if index < step {
                            Image(systemName: "checkmark")
                                .font(.caption2.bold())
                                .foregroundStyle(.white)
                        } else {
                            Text("\(index + 1)")
                                .font(.caption2.bold())
                                .foregroundStyle(index <= step ? Color.white : Color.secondary)
                        }
                    }
                    .frame(width: 22, height: 22)
                    Text(title)
                        .font(.caption.weight(index == step ? .semibold : .regular))
                        .foregroundStyle(index <= step ? Color.primary : Color.secondary)
                }
                if index < steps.count - 1 {
                    Rectangle()
                        .fill(index < step ? StudioPalette.indigo : Color.secondary.opacity(0.16))
                        .frame(maxWidth: .infinity, maxHeight: 1)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Setup progress")
        .accessibilityValue("Step \(step + 1) of \(steps.count): \(steps[step])")
    }

    private var welcomeStep: some View {
        VStack(spacing: 22) {
            ZStack {
                Circle()
                    .fill(StudioPalette.indigo.opacity(0.12))
                    .frame(width: 142, height: 142)
                Circle()
                    .stroke(StudioPalette.cyan.opacity(0.45), lineWidth: 1)
                    .frame(width: 112, height: 112)
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 52, weight: .medium))
                    .foregroundStyle(
                        LinearGradient(colors: [StudioPalette.indigo, StudioPalette.cyan], startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
            }
            .accessibilityHidden(true)

            VStack(spacing: 9) {
                Text("Welcome to PXE Studio")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                Text("Turn this Mac into a safe, beautiful network boot host—without replacing your router or hiding what is happening.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 560)
            }

            HStack(spacing: 24) {
                welcomeFeature("ProxyDHCP", "shield.checkered")
                welcomeFeature("Signed boot paths", "checkmark.seal")
                welcomeFeature("Live sessions", "waveform.path.ecg")
            }
        }
        .padding(44)
    }

    private var storageStep: some View {
        VStack(spacing: 24) {
            onboardingSymbol("externaldrive.badge.plus", tint: StudioPalette.indigo)
            VStack(spacing: 8) {
                Text("Protected managed storage").font(.title.bold())
                Text("The privileged helper keeps original ISOs, extracted bootstrap assets, checksums, and its catalog inside one controlled system library.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 520)
            }

            StudioCard {
                HStack(spacing: 13) {
                    Image(systemName: "folder.fill").foregroundStyle(StudioPalette.cyan)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Library folder").font(.caption).foregroundStyle(.secondary)
                        Text(model.libraryLocation).font(.callout).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    Text("System managed")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: 560)

            Label("Only files inside this library can be served to PXE clients.", systemImage: "lock.shield.fill")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(44)
    }

    private var networkStep: some View {
        VStack(spacing: 22) {
            onboardingSymbol("cable.connector.horizontal", tint: StudioPalette.cyan)
            VStack(spacing: 8) {
                Text("Connect the wired network").font(.title.bold())
                Text("Select the Ethernet interface attached to the same switch as your PXE clients.")
                    .font(.callout).foregroundStyle(.secondary)
            }

            StudioCard {
                VStack(spacing: 15) {
                    Picker("Interface", selection: interfaceSelection) {
                        if model.availableInterfaces.isEmpty {
                            Text("No active wired IPv4 interface").tag("")
                        }
                        ForEach(model.availableInterfaces) { interface in
                            Text(interface.menuTitle).tag(interface.name)
                        }
                    }
                    Divider()
                    HStack {
                        Label(routerCheckTitle, systemImage: routerCheckSymbol)
                            .foregroundStyle(routerCheckColor)
                        Spacer()
                        Button(routerCheck == nil ? "Run Discovery" : "Run Again") {
                            model.runDiagnostics()
                        }
                        .disabled(model.isPerformingCommand || (model.usesPrivilegedService && model.helperStatus != .enabled))
                    }
                    StudioHelperApprovalControl()
                }
            }
            .frame(maxWidth: 560)

            Text("System approval is requested only when you register the signed helper. Network services still remain stopped until you explicitly start them.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 520)
        }
        .padding(40)
    }

    private var readyStep: some View {
        VStack(spacing: 24) {
            onboardingSymbol("sparkles.rectangle.stack.fill", tint: StudioPalette.mint)
            VStack(spacing: 8) {
                Text("Your studio is ready").font(.title.bold())
                Text("Import a supported ISO, review its detected recipe, then start the server when the ASUS is connected to the same switch.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 540)
            }

            HStack(spacing: 12) {
                readyItem("Interface", model.interfaceName, "cable.connector")
                readyItem("Server address", model.serverAddress, "number")
                readyItem("DHCP mode", "Safe proxy", "shield.checkered")
            }
            .frame(maxWidth: 600)

            Label("No service starts automatically after setup or reboot.", systemImage: "power")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(44)
    }

    private func welcomeFeature(_ title: String, _ symbol: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.title2).foregroundStyle(StudioPalette.cyan)
            Text(title).font(.caption.weight(.semibold))
        }
        .frame(width: 120)
        .accessibilityElement(children: .combine)
    }

    private func onboardingSymbol(_ symbol: String, tint: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 40, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: 94, height: 94)
            .background(tint.opacity(0.11), in: Circle())
            .accessibilityHidden(true)
    }

    private func readyItem(_ title: String, _ value: String, _ symbol: String) -> some View {
        StudioCard(padding: 14) {
            VStack(spacing: 8) {
                Image(systemName: symbol).foregroundStyle(StudioPalette.cyan)
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.callout.weight(.semibold)).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .combine)
    }

    private func binding<Value>(_ keyPath: ReferenceWritableKeyPath<StudioAppModel, Value>) -> Binding<Value> {
        Binding(
            get: { model[keyPath: keyPath] },
            set: { model[keyPath: keyPath] = $0 }
        )
    }

    private var routerCheck: StudioDiagnosticCheck? {
        model.snapshot.diagnostics.first { $0.title.localizedCaseInsensitiveContains("router dhcp") }
    }

    private var routerCheckTitle: String {
        guard let routerCheck else {
            return model.usesPrivilegedService && model.helperStatus != .enabled
                ? "Approve the helper to check router DHCP"
                : "Router DHCP has not been checked"
        }
        return routerCheck.detail
    }

    private var routerCheckSymbol: String {
        switch routerCheck?.status {
        case .passed: "checkmark.circle.fill"
        case .failed: "xmark.circle.fill"
        case .warning: "exclamationmark.circle.fill"
        case .running: "clock.fill"
        case nil: "network"
        }
    }

    private var routerCheckColor: Color {
        guard let status = routerCheck?.status else { return .primary }
        return StudioPalette.diagnosticColor(status)
    }

    private var interfaceSelection: Binding<String> {
        Binding(
            get: { model.interfaceName },
            set: { model.selectNetworkInterface($0) }
        )
    }

    private func changeStep(to newStep: Int) {
        if reduceMotion { step = newStep }
        else {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.88)) { step = newStep }
        }
    }
}

struct StudioHelperApprovalControl: View {
    @Environment(StudioAppModel.self) private var model

    var body: some View {
        HStack(spacing: 10) {
            Label("Privileged helper", systemImage: helperSymbol)
                .foregroundStyle(model.helperStatus == .enabled ? StudioPalette.mint : Color.primary)
            Spacer()
            switch model.helperStatus {
            case .enabled:
                StudioStatusPill(text: "Enabled", symbol: "checkmark.shield.fill", color: StudioPalette.mint)
            case .requiresApproval:
                Button("Open System Settings") { model.openHelperApprovalSettings() }
            case .notRegistered:
                Button("Register Helper") { model.requestHelperRegistration() }
            case .notFound:
                Text("Developer build")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var helperSymbol: String {
        switch model.helperStatus {
        case .enabled: "checkmark.shield.fill"
        case .requiresApproval: "exclamationmark.shield.fill"
        case .notRegistered: "lock.shield"
        case .notFound: "hammer.fill"
        }
    }
}
