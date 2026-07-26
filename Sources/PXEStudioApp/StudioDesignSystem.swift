import SwiftUI

enum StudioPalette {
    static let indigo = Color(red: 0.38, green: 0.36, blue: 0.98)
    static let cyan = Color(red: 0.11, green: 0.78, blue: 0.92)
    static let mint = Color(red: 0.20, green: 0.84, blue: 0.66)
    static let amber = Color(red: 1.00, green: 0.67, blue: 0.24)
    static let rose = Color(red: 0.98, green: 0.36, blue: 0.52)
    static let graphite = Color(red: 0.055, green: 0.063, blue: 0.09)

    static func phaseColor(_ phase: StudioServerPhase) -> Color {
        switch phase {
        case .online: mint
        case .starting, .stopping: cyan
        case .degraded: amber
        case .offline: .secondary
        }
    }

    static func readinessColor(_ readiness: StudioImageReadiness) -> Color {
        switch readiness {
        case .ready: mint
        case .actionRequired: amber
        case .importing: cyan
        case .unsupported: rose
        }
    }

    static func sessionColor(_ stage: StudioSessionStage) -> Color {
        switch stage {
        case .complete: mint
        case .failed: rose
        case .discovering, .chainloading, .menu: indigo
        case .transferring, .installer: cyan
        }
    }

    static func diagnosticColor(_ status: StudioDiagnosticStatus) -> Color {
        switch status {
        case .passed: mint
        case .warning: amber
        case .failed: rose
        case .running: cyan
        }
    }

    static func activityColor(_ level: StudioActivityLevel) -> Color {
        switch level {
        case .info: cyan
        case .success: mint
        case .warning: amber
        case .error: rose
        }
    }
}

struct StudioWorkspaceBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            if !reduceTransparency {
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [StudioPalette.graphite, Color(red: 0.08, green: 0.075, blue: 0.14)]
                        : [Color(nsColor: .windowBackgroundColor), StudioPalette.indigo.opacity(0.06)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [StudioPalette.cyan.opacity(colorScheme == .dark ? 0.12 : 0.07), .clear],
                    center: .topTrailing,
                    startRadius: 10,
                    endRadius: 620
                )
                RadialGradient(
                    colors: [StudioPalette.indigo.opacity(colorScheme == .dark ? 0.16 : 0.08), .clear],
                    center: .bottomLeading,
                    startRadius: 10,
                    endRadius: 720
                )
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct StudioCard<Content: View>: View {
    private let content: Content
    private let padding: CGFloat

    init(padding: CGFloat = 18, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .background(StudioCardBackground())
    }
}

private struct StudioCardBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(
                reduceTransparency
                    ? AnyShapeStyle(Color(nsColor: .controlBackgroundColor))
                    : AnyShapeStyle(.regularMaterial)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(
                        Color.primary.opacity(contrast == .increased ? 0.22 : colorScheme == .dark ? 0.10 : 0.08),
                        lineWidth: contrast == .increased ? 1.5 : 1
                    )
            }
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.18 : 0.08), radius: 18, y: 8)
    }
}

struct LiquidControlModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 27.0, *), !reduceTransparency {
            content.glassEffect(.regular.tint(tint).interactive(), in: shape)
        } else {
            content
                .background(tint ?? .clear, in: shape)
                .background(.regularMaterial, in: shape)
                .overlay { shape.strokeBorder(Color.primary.opacity(0.11), lineWidth: 1) }
        }
    }
}

extension View {
    func studioLiquidControl<S: InsettableShape>(
        in shape: S,
        tint: Color? = StudioPalette.indigo.opacity(0.12)
    ) -> some View {
        modifier(LiquidControlModifier(shape: shape, tint: tint))
    }
}

struct StudioSectionHeader: View {
    let title: String
    let subtitle: String?
    var actionTitle: String?
    var action: (() -> Void)?

    init(_ title: String, subtitle: String? = nil, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.title2.weight(.semibold))
                if let subtitle {
                    Text(subtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderless)
                    .foregroundStyle(StudioPalette.cyan)
            }
        }
    }
}

struct StudioStatusPill: View {
    let text: String
    let symbol: String
    let color: Color

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(color.opacity(0.11), in: Capsule())
            .overlay { Capsule().strokeBorder(color.opacity(0.22), lineWidth: 1) }
            .accessibilityElement(children: .combine)
    }
}

struct StudioMetricCard: View {
    let title: String
    let value: String
    let detail: String
    let symbol: String
    let tint: Color

    var body: some View {
        StudioCard(padding: 16) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 38, height: 38)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(value)
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct StudioEmptyState: View {
    let symbol: String
    let title: String
    let detail: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(StudioPalette.cyan)
                .symbolRenderingMode(.hierarchical)
            Text(title)
                .font(.headline)
            Text(detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .tint(StudioPalette.indigo)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 220)
        .padding(24)
        .accessibilityElement(children: .contain)
    }
}

struct StudioPageHeader: View {
    let title: String
    let subtitle: String
    let symbol: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(StudioPalette.cyan)
                .frame(width: 42, height: 42)
                .background(StudioPalette.cyan.opacity(0.11), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.largeTitle.weight(.bold))
                Text(subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}

struct StudioServerToggle: View {
    @Environment(StudioAppModel.self) private var model

    var body: some View {
        Button(action: model.toggleServer) {
            HStack(spacing: 9) {
                if model.isPerformingCommand {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: model.isOnline ? "stop.fill" : "play.fill")
                }
                Text(model.isPerformingCommand ? (model.lastCommandLabel ?? "Working…") : model.serverToggleTitle)
                    .fontWeight(.semibold)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(model.isOnline ? StudioPalette.rose : .white)
        .studioLiquidControl(
            in: Capsule(),
            tint: model.isOnline ? StudioPalette.rose.opacity(0.14) : StudioPalette.indigo.opacity(0.38)
        )
        .disabled(!model.canToggleServer)
        .keyboardShortcut("r", modifiers: [.command, .shift])
        .help(
            model.isOnline
                ? "Stop all PXE services"
                : model.canToggleServer
                    ? "Run preflight checks and start PXE services"
                    : "Enable the privileged helper before starting production services"
        )
        .accessibilityLabel(model.shouldOfferServerStop ? "Stop PXE server" : "Start PXE server")
    }
}

struct StudioLiveDot: View {
    let isLive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        Circle()
            .fill(isLive ? StudioPalette.mint : Color.secondary)
            .frame(width: 8, height: 8)
            .overlay {
                if isLive && !reduceMotion {
                    Circle()
                        .stroke(StudioPalette.mint.opacity(0.65), lineWidth: 2)
                        .scaleEffect(pulse ? 2.1 : 1)
                        .opacity(pulse ? 0 : 0.8)
                }
            }
            .onAppear {
                guard isLive, !reduceMotion else { return }
                withAnimation(.easeOut(duration: 1.5).repeatForever(autoreverses: false)) {
                    pulse = true
                }
            }
            .accessibilityHidden(true)
    }
}
