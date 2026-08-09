import SwiftUI

enum StudioBrand {
    static let displayName = "PXEase"
    static let githubUsername = "T-J-X"
    static let githubProfileURL = URL(string: "https://github.com/T-J-X")!
    static let creationYear = 2026
}

enum StudioPalette {
    enum SemanticRole: CaseIterable {
        case indigo
        case cyan
        case mint
        case amber
        case rose
    }

    enum Appearance: CaseIterable {
        case light
        case dark
    }

    enum Contrast: CaseIterable {
        case standard
        case increased
    }

    struct RGB: Equatable {
        let red: Double
        let green: Double
        let blue: Double

        func blended(over background: RGB, opacity: Double) -> RGB {
            RGB(
                red: red * opacity + background.red * (1 - opacity),
                green: green * opacity + background.green * (1 - opacity),
                blue: blue * opacity + background.blue * (1 - opacity)
            )
        }
    }

    static let indigo = semanticColor(.indigo)
    static let cyan = semanticColor(.cyan)
    static let mint = semanticColor(.mint)
    static let amber = semanticColor(.amber)
    static let rose = semanticColor(.rose)
    static let backgroundWindow = Color(red: 9.0 / 255.0, green: 12.0 / 255.0, blue: 20.0 / 255.0) // #090C14
    static let workspacePanel = Color(red: 17.0 / 255.0, green: 22.0 / 255.0, blue: 31.0 / 255.0) // #11161F
    static let frostedNavy = Color(red: 5.0 / 255.0, green: 18.0 / 255.0, blue: 34.0 / 255.0) // #051222
    static let raisedSurface = Color(red: 32.0 / 255.0, green: 41.0 / 255.0, blue: 54.0 / 255.0) // #202936
    static let hoverSurface = Color(red: 41.0 / 255.0, green: 54.0 / 255.0, blue: 71.0 / 255.0) // #293647
    static let primaryAction = Color(nsColor: NSColor(name: nil) { appearance in
        let match = appearance.bestMatch(from: [
            .accessibilityHighContrastDarkAqua,
            .accessibilityHighContrastAqua,
            .darkAqua,
            .aqua,
        ])
        let isDark = match == .darkAqua || match == .accessibilityHighContrastDarkAqua
        let isIncreased = match == .accessibilityHighContrastAqua
            || match == .accessibilityHighContrastDarkAqua
        let rgb = primaryActionRGB(
            appearance: isDark ? .dark : .light,
            contrast: isIncreased ? .increased : .standard
        )
        return NSColor(
            srgbRed: CGFloat(rgb.red),
            green: CGFloat(rgb.green),
            blue: CGFloat(rgb.blue),
            alpha: 1
        )
    })
    static let graphite = Color(red: 9.0 / 255.0, green: 12.0 / 255.0, blue: 20.0 / 255.0) // #090C14
    static let interactiveTiffanyRGB = RGB(red: 61.0 / 255.0, green: 181.0 / 255.0, blue: 1) // #3DB5FF
    static let activeBlueRGB = RGB(red: 22.0 / 255.0, green: 114.0 / 255.0, blue: 249.0 / 255.0) // #1672F9
    static let accessibleActiveFillRGB = RGB(red: 12.0 / 255.0, green: 102.0 / 255.0, blue: 228.0 / 255.0) // #0C66E4
    static let brandInkRGB = RGB(red: 4.0 / 255.0, green: 11.0 / 255.0, blue: 24.0 / 255.0) // #040B18
    static let runningActionRGB = RGB(red: 19.0 / 255.0, green: 122.0 / 255.0, blue: 74.0 / 255.0) // #137A4A
    static let interactiveTiffany = color(interactiveTiffanyRGB)
    static let activeBlue = color(activeBlueRGB)
    static let accessibleActiveFill = color(accessibleActiveFillRGB)
    static let brandInk = color(brandInkRGB)
    static let runningAction = color(runningActionRGB)

    static func semanticRGB(
        _ role: SemanticRole,
        appearance: Appearance,
        contrast: Contrast
    ) -> RGB {
        switch (appearance, contrast, role) {
        case (.light, .standard, .indigo): RGB(red: 0.29, green: 0.22, blue: 0.72)
        case (.light, .standard, .cyan): RGB(red: 0.00, green: 0.39, blue: 0.50)
        case (.light, .standard, .mint): RGB(red: 0.00, green: 0.39, blue: 0.25)
        case (.light, .standard, .amber): RGB(red: 0.48, green: 0.29, blue: 0.00)
        case (.light, .standard, .rose): RGB(red: 0.68, green: 0.08, blue: 0.24)
        case (.dark, .standard, .indigo): RGB(red: 0.58, green: 0.56, blue: 1.00)
        case (.dark, .standard, .cyan): RGB(red: 0.25, green: 0.82, blue: 0.95)
        case (.dark, .standard, .mint): RGB(red: 0.30, green: 0.88, blue: 0.70)
        case (.dark, .standard, .amber): RGB(red: 1.00, green: 0.72, blue: 0.33)
        case (.dark, .standard, .rose): RGB(red: 1.00, green: 0.47, blue: 0.60)
        case (.light, .increased, .indigo): RGB(red: 0.23, green: 0.16, blue: 0.62)
        case (.light, .increased, .cyan): RGB(red: 0.00, green: 0.30, blue: 0.40)
        case (.light, .increased, .mint): RGB(red: 0.00, green: 0.30, blue: 0.18)
        case (.light, .increased, .amber): RGB(red: 0.38, green: 0.22, blue: 0.00)
        case (.light, .increased, .rose): RGB(red: 0.56, green: 0.02, blue: 0.17)
        case (.dark, .increased, .indigo): RGB(red: 0.70, green: 0.68, blue: 1.00)
        case (.dark, .increased, .cyan): RGB(red: 0.46, green: 0.90, blue: 1.00)
        case (.dark, .increased, .mint): RGB(red: 0.46, green: 0.95, blue: 0.78)
        case (.dark, .increased, .amber): RGB(red: 1.00, green: 0.82, blue: 0.52)
        case (.dark, .increased, .rose): RGB(red: 1.00, green: 0.62, blue: 0.70)
        }
    }

    static func primaryActionRGB(
        appearance: Appearance,
        contrast: Contrast
    ) -> RGB {
        switch (appearance, contrast) {
        case (.light, .standard): RGB(red: 0.34, green: 0.24, blue: 0.68)
        case (.light, .increased): RGB(red: 0.28, green: 0.18, blue: 0.60)
        case (.dark, .standard): RGB(red: 0.50, green: 0.36, blue: 0.80)
        case (.dark, .increased): RGB(red: 0.52, green: 0.36, blue: 0.82)
        }
    }

    private static func semanticColor(_ role: SemanticRole) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [
                .accessibilityHighContrastDarkAqua,
                .accessibilityHighContrastAqua,
                .darkAqua,
                .aqua,
            ])
            let isDark = match == .darkAqua || match == .accessibilityHighContrastDarkAqua
            let isIncreased = match == .accessibilityHighContrastAqua
                || match == .accessibilityHighContrastDarkAqua
            let rgb = semanticRGB(
                role,
                appearance: isDark ? .dark : .light,
                contrast: isIncreased ? .increased : .standard
            )
            return NSColor(
                srgbRed: CGFloat(rgb.red),
                green: CGFloat(rgb.green),
                blue: CGFloat(rgb.blue),
                alpha: 1
            )
        })
    }

    private static func color(_ rgb: RGB) -> Color {
        Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    static func phaseColor(_ phase: StudioServerPhase) -> Color {
        switch phase {
        case .online: mint
        case .starting, .stopping: cyan
        case .degraded: amber
        case .offline: .secondary
        }
    }

    static func shellStatusColor(_ snapshot: StudioSnapshot) -> Color {
        switch snapshot.connectionState {
        case .unavailable: rose
        case .stale: amber
        case .available: phaseColor(snapshot.phase)
        }
    }

    static func shellStatusColor(_ status: StudioShellStatus) -> Color {
        switch status {
        case .online: mint
        case .starting, .stopping: cyan
        case .stale, .attention: amber
        case .disconnected: rose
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
    static let dependencyNode: CGFloat = 11
    static let button: CGFloat = 14
}

enum StudioSidebarRowVisualState: Equatable {
    case inactive
    case hovered
    case selected

    var horizontalScale: CGFloat {
        1
    }

    var verticalScale: CGFloat {
        1
    }
}

enum StudioTypography {
    static let screenTitle = Font.system(size: 36, weight: .bold, design: .default)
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
        systemReduceTransparency
    }

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            if !reduceTransparency {
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [StudioPalette.backgroundWindow, StudioPalette.workspacePanel]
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
                RadialGradient(
                    colors: [StudioPalette.activeBlue.opacity(colorScheme == .dark ? 0.10 : 0.035), .clear],
                    center: .bottomLeading,
                    startRadius: 12,
                    endRadius: 560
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
            .background { StudioSurfaceBackground(surface: surface) }
    }
}

struct StudioSurfaceBackground: View {
    let surface: StudioSurface

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency

    private var reduceTransparency: Bool {
        systemReduceTransparency
    }

    private var increasedContrast: Bool {
        systemContrast == .increased
    }

    private var fill: AnyShapeStyle {
        if reduceTransparency {
            return AnyShapeStyle(
                surface == .inspector
                    ? Color(nsColor: .underPageBackgroundColor)
                    : (colorScheme == .dark ? StudioPalette.workspacePanel : Color(nsColor: .controlBackgroundColor))
            )
        }
        switch surface {
        case .content: return AnyShapeStyle(Color.clear)
        case .grouped: return AnyShapeStyle(.ultraThinMaterial)
        case .elevated, .inspector: return AnyShapeStyle(.thinMaterial)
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

struct StudioFrostedNavyPanel: View {
    var cornerRadius: CGFloat = StudioRadius.elevated

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    var body: some View {
        shape
            .fill(
                reduceTransparency
                    ? AnyShapeStyle(StudioPalette.workspacePanel)
                    : AnyShapeStyle(.thinMaterial)
            )
            .overlay {
                if !reduceTransparency {
                    shape.fill(
                        LinearGradient(
                            colors: colorScheme == .dark
                                ? [
                                    StudioPalette.frostedNavy.opacity(0.78),
                                    StudioPalette.frostedNavy.opacity(0.62),
                                ]
                                : [
                                    Color.white.opacity(0.34),
                                    StudioPalette.interactiveTiffany.opacity(0.08),
                                ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
            }
            .overlay {
                shape.strokeBorder(
                    Color.primary.opacity(contrast == .increased ? 0.30 : 0.13),
                    lineWidth: contrast == .increased ? 1.5 : 1
                )
            }
            .accessibilityHidden(true)
    }
}

struct LiquidControlModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool

    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        if systemReduceTransparency {
            content
                .background(Color(nsColor: .controlBackgroundColor), in: shape)
                .overlay { shape.strokeBorder(Color.primary.opacity(0.22), lineWidth: 1) }
        } else if #available(macOS 26.0, *) {
            content.glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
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
        tint: Color? = StudioPalette.indigo.opacity(0.12),
        interactive: Bool = false
    ) -> some View {
        modifier(LiquidControlModifier(shape: shape, tint: tint, interactive: interactive))
    }

    func studioContentWidth(_ maximum: CGFloat = 1_180) -> some View {
        frame(maxWidth: maximum, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
    }
}

struct StudioSidebarBrandMark: View {
    private let buildInfo = StudioBuildInfo()

    var body: some View {
        VStack(spacing: StudioSpacing.xSmall) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 126, height: 126)

            VStack(spacing: 1) {
                Text(StudioBrand.displayName)
                    .font(.custom("Avenir Next", size: 17, relativeTo: .headline).weight(.semibold))
                    .tracking(0.2)

                Text("Version \(buildInfo.version)")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(StudioBrand.displayName), version \(buildInfo.version)")
        .accessibilityIdentifier("sidebar.brand")
    }
}

struct StudioSidebarRowBackground: View {
    let state: StudioSidebarRowVisualState

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private let shape = RoundedRectangle(
        cornerRadius: StudioRadius.button,
        style: .continuous
    )

    var body: some View {
        Group {
            switch state {
            case .inactive:
                Color.clear
            case .hovered:
                if reduceTransparency {
                    shape
                        .fill(StudioPalette.interactiveTiffany.opacity(0.20))
                        .overlay {
                            shape.strokeBorder(
                                StudioPalette.interactiveTiffany.opacity(0.62),
                                lineWidth: colorSchemeContrast == .increased ? 1.5 : 1
                            )
                        }
                } else {
                    shape
                        .fill(StudioPalette.interactiveTiffany.opacity(0.08))
                        .studioLiquidControl(
                            in: shape,
                            tint: StudioPalette.interactiveTiffany.opacity(0.24),
                            interactive: true
                        )
                }
            case .selected:
                shape
                    .fill(StudioPalette.activeBlue)
                    .overlay {
                        shape.strokeBorder(
                            StudioPalette.interactiveTiffany.opacity(
                                colorSchemeContrast == .increased ? 0.90 : 0.58
                            ),
                            lineWidth: colorSchemeContrast == .increased ? 1.5 : 1
                        )
                    }
            }
        }
        .scaleEffect(x: state.horizontalScale, y: state.verticalScale)
        .animation(
            reduceMotion ? nil : .snappy(duration: 0.18, extraBounce: 0.03),
            value: state
        )
        .accessibilityHidden(true)
    }
}

struct StudioSectionHeader: View {
    let title: String
    let subtitle: String?
    var actionTitle: String?
    var actionDisabled = false
    var action: (() -> Void)?

    init(
        _ title: String,
        subtitle: String? = nil,
        actionTitle: String? = nil,
        actionDisabled: Bool = false,
        action: (() -> Void)? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.actionTitle = actionTitle
        self.actionDisabled = actionDisabled
        self.action = action
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: StudioSpacing.medium) {
                titleBlock
                Spacer(minLength: StudioSpacing.medium)
                actionButton
            }
            VStack(alignment: .leading, spacing: StudioSpacing.small) {
                titleBlock
                actionButton
            }
        }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
            Text(title).font(StudioTypography.sectionTitle)
            if let subtitle {
                Text(subtitle)
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var actionButton: some View {
        if let actionTitle, let action {
            Button(actionTitle, action: action)
                .buttonStyle(.borderless)
                .disabled(actionDisabled)
        }
    }
}

struct StudioCountedSectionHeader: View {
    let title: String
    let subtitle: String
    let symbol: String
    let count: Int
    let countAccessibilityLabel: String

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
            HStack {
                Label(title, systemImage: symbol)
                    .font(StudioTypography.sectionTitle)
                Spacer()
                Text(count, format: .number)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(countAccessibilityLabel)
            }
            Text(subtitle)
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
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

struct StudioNotice: View {
    let title: String
    let detail: String
    let symbol: String
    let tint: Color
    var actionTitle: String?
    var action: (() -> Void)?
    var actionAccessibilityIdentifier: String? = nil
    var actionDisabled = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: StudioSpacing.medium) {
                noticeContent
                Spacer(minLength: StudioSpacing.medium)
                actionButton
            }
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                noticeContent
                actionButton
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

    private var noticeContent: some View {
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
        }
    }

    @ViewBuilder
    private var actionButton: some View {
        if let actionTitle, let action {
            if let actionAccessibilityIdentifier {
                Button(actionTitle, action: action)
                    .accessibilityIdentifier(actionAccessibilityIdentifier)
                    .disabled(actionDisabled)
            } else {
                Button(actionTitle, action: action)
                    .disabled(actionDisabled)
            }
        }
    }
}

struct StudioPropertyRow: View {
    let title: String
    let value: String
    var symbol: String?
    var monospaced = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: StudioSpacing.small) {
                propertyLabel
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: StudioSpacing.medium)
                propertyValue
                    .fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                propertyLabel
                propertyValue
                    .multilineTextAlignment(.leading)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var propertyLabel: some View {
        HStack(spacing: StudioSpacing.small) {
            if let symbol {
                Image(systemName: symbol)
                    .foregroundStyle(StudioPalette.cyan)
                    .frame(width: 16)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var propertyValue: some View {
        Text(value)
            .font(monospaced ? StudioTypography.log : StudioTypography.body)
            .multilineTextAlignment(.trailing)
            .textSelection(.enabled)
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
                    .tint(StudioPalette.primaryAction)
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
    let accessibilityIdentifier: String

    var body: some View {
        HStack(spacing: StudioSpacing.large) {
            Image(systemName: symbol)
                .symbolRenderingMode(.monochrome)
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(Color.primary)
                .frame(width: 52, height: 52)
                .studioLiquidControl(
                    in: RoundedRectangle(cornerRadius: StudioRadius.button, style: .continuous),
                    tint: StudioPalette.interactiveTiffany.opacity(0.08)
                )
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                Text(title).font(StudioTypography.screenTitle)
                Text(subtitle).font(.body).foregroundStyle(.secondary)
            }
            Spacer(minLength: StudioSpacing.medium)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(accessibilityIdentifier)
    }
}

struct StudioServerToggle: View {
    @Environment(StudioAppModel.self) private var model
    var fillsWidth = false
    var minimumWidth: CGFloat = 116

    private var accent: StudioServerActionAccent {
        .resolve(
            phase: model.snapshot.phase,
            isConfirmedOnline: model.isConfirmedOnline,
            isCommandRunning: model.isServerCommandRunning
        )
    }

    private var title: String {
        guard model.isServerCommandRunning else { return model.serverToggleTitle }
        return model.shouldOfferServerStop ? "Stopping…" : "Starting…"
    }

    var body: some View {
        Button(action: model.toggleServer) {
            HStack(spacing: StudioSpacing.small) {
                if model.isServerCommandRunning {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: model.shouldOfferServerStop ? "stop.fill" : "play.fill")
                }
                Text(title)
                    .fontWeight(.semibold)
            }
            .frame(minWidth: minimumWidth, maxWidth: fillsWidth ? .infinity : nil)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .tint(accent.tint)
        .foregroundStyle(accent.foreground)
        .disabled(!model.canToggleServer)
        .help(model.serverToggleHelp)
        .accessibilityLabel(
            model.isServerCommandRunning
                ? "Server command in progress"
                : model.shouldOfferServerStop ? "Stop PXE server" : "Start PXE server"
        )
        .accessibilityValue(model.snapshot.phase.title)
        .accessibilityHint(model.serverToggleHelp)
    }
}

enum StudioServerActionAccent: Equatable {
    case idle
    case transitioning
    case running
    case attention

    static func resolve(
        phase: StudioServerPhase,
        isConfirmedOnline: Bool,
        isCommandRunning: Bool
    ) -> Self {
        if isCommandRunning { return .transitioning }

        return switch phase {
        case .offline: .idle
        case .starting, .stopping: .transitioning
        case .online: isConfirmedOnline ? .running : .attention
        case .degraded: .attention
        }
    }

    var tint: Color {
        switch self {
        case .idle: StudioPalette.activeBlue
        case .transitioning: StudioPalette.interactiveTiffany
        case .running: StudioPalette.runningAction
        case .attention: StudioPalette.amber
        }
    }

    var foreground: Color {
        switch self {
        case .idle, .transitioning:
            StudioPalette.brandInk
        case .running:
            .white
        case .attention:
            Color(nsColor: NSColor(name: nil) { appearance in
                let match = appearance.bestMatch(from: [
                    .accessibilityHighContrastDarkAqua,
                    .accessibilityHighContrastAqua,
                    .darkAqua,
                    .aqua,
                ])
                let isDark = match == .darkAqua || match == .accessibilityHighContrastDarkAqua
                let rgb = foregroundRGB(appearance: isDark ? .dark : .light)
                return NSColor(
                    srgbRed: CGFloat(rgb.red),
                    green: CGFloat(rgb.green),
                    blue: CGFloat(rgb.blue),
                    alpha: 1
                )
            })
        }
    }

    func tintRGB(
        appearance: StudioPalette.Appearance,
        contrast: StudioPalette.Contrast
    ) -> StudioPalette.RGB {
        switch self {
        case .idle:
            StudioPalette.activeBlueRGB
        case .transitioning:
            StudioPalette.interactiveTiffanyRGB
        case .running:
            StudioPalette.runningActionRGB
        case .attention:
            StudioPalette.semanticRGB(.amber, appearance: appearance, contrast: contrast)
        }
    }

    func foregroundRGB(appearance: StudioPalette.Appearance) -> StudioPalette.RGB {
        switch self {
        case .idle, .transitioning:
            StudioPalette.brandInkRGB
        case .running:
            StudioPalette.RGB(red: 1, green: 1, blue: 1)
        case .attention:
            appearance == .dark
                ? StudioPalette.brandInkRGB
                : StudioPalette.RGB(red: 1, green: 1, blue: 1)
        }
    }
}

struct StudioRunChecksButton: View {
    @Environment(StudioAppModel.self) private var model
    var fillsWidth = false
    var minimumWidth: CGFloat = 112
    var accessibilityIdentifier = "toolbar.runChecks"

    var body: some View {
        Button(action: model.runDiagnostics) {
            HStack(spacing: StudioSpacing.small) {
                if model.isDiagnosticsRunning {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "checkmark.shield.fill")
                }

                Text(model.isDiagnosticsRunning ? "Checking…" : "Run Checks")
                    .fontWeight(.semibold)
            }
            .frame(minWidth: minimumWidth, maxWidth: fillsWidth ? .infinity : nil)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .tint(StudioPalette.interactiveTiffany)
        .foregroundStyle(StudioPalette.brandInk)
        .disabled(!model.canRunDiagnostics)
        .help(model.diagnosticsActionHelp)
        .accessibilityLabel(
            model.isDiagnosticsRunning ? "Running network checks" : "Run network checks"
        )
        .accessibilityValue(model.preflightState.title)
        .accessibilityHint(model.diagnosticsActionHelp)
        .accessibilityIdentifier(accessibilityIdentifier)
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
