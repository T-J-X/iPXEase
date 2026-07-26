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

enum StudioSpacing {
    static let xSmall: CGFloat = 4
    static let small: CGFloat = 8
    static let medium: CGFloat = 12
    static let large: CGFloat = 16
    static let xLarge: CGFloat = 20
    static let page: CGFloat = 24
    static let section: CGFloat = 32
}

enum StudioRadius {
    static let control: CGFloat = 8
    static let group: CGFloat = 10
    static let elevated: CGFloat = 12
}

enum StudioTypography {
    static let screenTitle = Font.title2.weight(.semibold)
    static let sectionTitle = Font.headline
    static let groupTitle = Font.callout.weight(.semibold)
    static let body = Font.callout
    static let secondaryBody = Font.callout
    static let caption = Font.caption
    static let status = Font.caption.weight(.semibold)
    static let networkData = Font.callout.monospaced()
    static let log = Font.caption.monospaced()
    static let metric = Font.title3.weight(.semibold).monospacedDigit()
}

enum StudioVisualEnvironment {
    static let forceReduceTransparency = ProcessInfo.processInfo.environment["PXE_STUDIO_REDUCE_TRANSPARENCY"] == "1"
    static let forceIncreaseContrast = ProcessInfo.processInfo.environment["PXE_STUDIO_INCREASE_CONTRAST"] == "1"
}

enum StudioSurface {
    case content
    case grouped
    case elevated
    case inspector
}

struct StudioWorkspaceBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency

    private var reduceTransparency: Bool {
        systemReduceTransparency || StudioVisualEnvironment.forceReduceTransparency
    }

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            if !reduceTransparency {
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [StudioPalette.graphite, Color(red: 0.065, green: 0.07, blue: 0.105)]
                        : [Color(nsColor: .windowBackgroundColor), StudioPalette.indigo.opacity(0.035)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [StudioPalette.cyan.opacity(colorScheme == .dark ? 0.055 : 0.035), .clear],
                    center: .topTrailing,
                    startRadius: 8,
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
    private let surface: StudioSurface

    init(
        padding: CGFloat = StudioSpacing.large,
        surface: StudioSurface = .grouped,
        @ViewBuilder content: () -> Content
    ) {
        self.padding = padding
        self.surface = surface
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .background(StudioSurfaceBackground(surface: surface))
    }
}

struct StudioSurfaceBackground: View {
    let surface: StudioSurface

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency

    private var reduceTransparency: Bool {
        systemReduceTransparency || StudioVisualEnvironment.forceReduceTransparency
    }

    private var increasedContrast: Bool {
        systemContrast == .increased || StudioVisualEnvironment.forceIncreaseContrast
    }

    private var fill: AnyShapeStyle {
        if reduceTransparency {
            return AnyShapeStyle(Color(nsColor: surface == .inspector ? .underPageBackgroundColor : .controlBackgroundColor))
        }
        switch surface {
        case .content: return AnyShapeStyle(Color.clear)
        case .grouped: return AnyShapeStyle(Color(nsColor: .controlBackgroundColor).opacity(colorScheme == .dark ? 0.74 : 0.88))
        case .elevated, .inspector: return AnyShapeStyle(.regularMaterial)
        }
    }

    var body: some View {
        RoundedRectangle(cornerRadius: StudioRadius.elevated, style: .continuous)
            .fill(fill)
            .overlay {
                RoundedRectangle(cornerRadius: StudioRadius.elevated, style: .continuous)
                    .strokeBorder(
                        Color.primary.opacity(increasedContrast ? 0.28 : colorScheme == .dark ? 0.105 : 0.075),
                        lineWidth: increasedContrast ? 1.5 : 1
                    )
            }
    }
}

struct LiquidControlModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?

    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        let reduceTransparency = systemReduceTransparency || StudioVisualEnvironment.forceReduceTransparency
        if #available(macOS 27.0, *), !reduceTransparency {
            content.glassEffect(.regular.tint(tint).interactive(), in: shape)
        } else {
            content
                .background(tint ?? .clear, in: shape)
                .background(.regularMaterial, in: shape)
                .overlay { shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 1) }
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

    func studioContentWidth(_ maximum: CGFloat = 1_180) -> some View {
        frame(maxWidth: maximum, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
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
        HStack(alignment: .firstTextBaseline, spacing: StudioSpacing.medium) {
            VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                Text(title).font(StudioTypography.sectionTitle)
                if let subtitle {
                    Text(subtitle)
                        .font(StudioTypography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: StudioSpacing.medium)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderless)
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
            .font(StudioTypography.status)
            .foregroundStyle(color)
            .padding(.horizontal, StudioSpacing.small)
            .padding(.vertical, StudioSpacing.xSmall)
            .background(color.opacity(0.105), in: Capsule())
            .overlay { Capsule().strokeBorder(color.opacity(0.24), lineWidth: 1) }
            .accessibilityElement(children: .combine)
    }
}

struct StudioLocalPreviewIndicator: View {
    var body: some View {
        HStack(spacing: StudioSpacing.medium) {
            Image(systemName: "hammer.fill")
                .foregroundStyle(StudioPalette.indigo)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                Text("Local Preview")
                    .font(StudioTypography.groupTitle)
                Text("Fixture data · no network changes")
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, StudioSpacing.medium)
        .padding(.vertical, StudioSpacing.small)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: StudioRadius.group, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: StudioRadius.group, style: .continuous)
                .strokeBorder(StudioPalette.indigo.opacity(0.28), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Local preview mode active")
        .accessibilityValue("Displayed records are fixture data and no network changes apply.")
    }
}

struct StudioNotice: View {
    let title: String
    let detail: String
    let symbol: String
    let tint: Color
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: StudioSpacing.medium) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                Text(title).font(StudioTypography.groupTitle)
                Text(detail)
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: StudioSpacing.medium)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
            }
        }
        .padding(StudioSpacing.medium)
        .background(tint.opacity(0.07), in: RoundedRectangle(cornerRadius: StudioRadius.group, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: StudioRadius.group, style: .continuous)
                .strokeBorder(tint.opacity(0.18), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
    }
}

struct StudioPropertyRow: View {
    let title: String
    let value: String
    var symbol: String?
    var monospaced = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: StudioSpacing.small) {
            if let symbol {
                Image(systemName: symbol)
                    .foregroundStyle(StudioPalette.cyan)
                    .frame(width: 16)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: StudioSpacing.medium)
            Text(value)
                .font(monospaced ? StudioTypography.log : StudioTypography.body)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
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
        StudioCard(padding: StudioSpacing.medium) {
            HStack(spacing: StudioSpacing.medium) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 30, height: 30)
                    .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: StudioRadius.control))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(StudioTypography.caption).foregroundStyle(.secondary)
                    Text(value).font(StudioTypography.metric)
                    Text(detail).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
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
        VStack(spacing: StudioSpacing.medium) {
            Image(systemName: symbol)
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(StudioPalette.cyan)
                .symbolRenderingMode(.hierarchical)
                .accessibilityHidden(true)
            Text(title).font(StudioTypography.sectionTitle)
            Text(detail)
                .font(StudioTypography.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .tint(StudioPalette.indigo)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 180)
        .padding(StudioSpacing.page)
        .accessibilityElement(children: .contain)
    }
}

struct StudioPageHeader: View {
    let title: String
    let subtitle: String
    let symbol: String

    var body: some View {
        HStack(spacing: StudioSpacing.medium) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(StudioPalette.cyan)
                .frame(width: 34, height: 34)
                .background(StudioPalette.cyan.opacity(0.09), in: RoundedRectangle(cornerRadius: StudioRadius.control))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(StudioTypography.screenTitle)
                Text(subtitle).font(StudioTypography.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: StudioSpacing.medium)
        }
        .accessibilityElement(children: .combine)
    }
}

struct StudioServerToggle: View {
    @Environment(StudioAppModel.self) private var model

    var body: some View {
        Button(action: model.toggleServer) {
            HStack(spacing: StudioSpacing.small) {
                if model.isPerformingCommand {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: model.shouldOfferServerStop ? "stop.fill" : "play.fill")
                }
                Text(model.isPerformingCommand ? (model.lastCommandLabel ?? "Working…") : model.serverToggleTitle)
                    .fontWeight(.semibold)
            }
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.regular)
        .tint(model.shouldOfferServerStop ? StudioPalette.rose : StudioPalette.indigo)
        .disabled(!model.canToggleServer)
        .keyboardShortcut("r", modifiers: [.command, .shift])
        .help(model.serverToggleHelp)
        .accessibilityLabel(model.shouldOfferServerStop ? "Stop PXE server" : "Start PXE server")
        .accessibilityHint(model.serverToggleHelp)
    }
}

struct StudioLiveDot: View {
    let isLive: Bool

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder((isLive ? StudioPalette.mint : Color.secondary).opacity(0.32), lineWidth: 1)
                .frame(width: 10, height: 10)
            Circle()
                .fill(isLive ? StudioPalette.mint : Color.secondary)
                .frame(width: 6, height: 6)
        }
        .accessibilityHidden(true)
    }
}
