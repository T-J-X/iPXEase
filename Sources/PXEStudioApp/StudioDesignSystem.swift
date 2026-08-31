import SwiftUI

enum StudioBrand {
    static let displayName = "PXEase"
    static let githubUsername = "T-J-X"
    static let githubProfileURL = URL(string: "https://github.com/T-J-X")!
    static let creationYear = 2026
}

enum StudioPalette {
    enum SurfaceRole: CaseIterable {
        case canvas
        case sidebar
        case grouped
        case elevated
        case inspector
    }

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
    static let canvas = surfaceColor(.canvas)
    static let sidebarSurface = surfaceColor(.sidebar)
    static let groupedSurface = surfaceColor(.grouped)
    static let elevatedSurface = surfaceColor(.elevated)
    static let inspectorSurface = surfaceColor(.inspector)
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
    /// Dark-standard export retained for palette inventories. Runtime hover
    /// uses `interactiveSkyRGB(appearance:contrast:)` so the same role stays
    /// airy on OLED black and readable on white.
    static let interactiveTiffanyRGB = interactiveSkyRGB(
        appearance: .dark,
        contrast: .standard
    )
    static let activeBlueRGB = RGB(red: 22.0 / 255.0, green: 114.0 / 255.0, blue: 249.0 / 255.0) // #1672F9
    static let accessibleActiveFillRGB = RGB(red: 12.0 / 255.0, green: 102.0 / 255.0, blue: 228.0 / 255.0) // #0C66E4
    static let brandInkRGB = RGB(red: 4.0 / 255.0, green: 11.0 / 255.0, blue: 24.0 / 255.0) // #040B18
    static let runningActionRGB = RGB(red: 19.0 / 255.0, green: 122.0 / 255.0, blue: 74.0 / 255.0) // #137A4A
    static let interactiveSky = interactiveColor()
    static let interactiveTiffany = interactiveSky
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

    static func surfaceRGB(
        _ role: SurfaceRole,
        appearance: Appearance,
        contrast: Contrast
    ) -> RGB {
        switch (appearance, contrast, role) {
        case (.light, .standard, .canvas): RGB(red: 245 / 255, green: 248 / 255, blue: 252 / 255)
        case (.light, .standard, .sidebar): RGB(red: 249 / 255, green: 251 / 255, blue: 254 / 255)
        case (.light, .standard, .grouped): RGB(red: 1, green: 1, blue: 1)
        case (.light, .standard, .elevated): RGB(red: 240 / 255, green: 245 / 255, blue: 250 / 255)
        case (.light, .standard, .inspector): RGB(red: 247 / 255, green: 250 / 255, blue: 253 / 255)
        case (.light, .increased, .canvas): RGB(red: 1, green: 1, blue: 1)
        case (.light, .increased, .sidebar): RGB(red: 1, green: 1, blue: 1)
        case (.light, .increased, .grouped): RGB(red: 1, green: 1, blue: 1)
        case (.light, .increased, .elevated): RGB(red: 236 / 255, green: 242 / 255, blue: 248 / 255)
        case (.light, .increased, .inspector): RGB(red: 1, green: 1, blue: 1)
        case (.dark, .standard, .canvas): RGB(red: 0, green: 0, blue: 0)
        case (.dark, .standard, .sidebar): RGB(red: 3 / 255, green: 6 / 255, blue: 10 / 255)
        case (.dark, .standard, .grouped): RGB(red: 8 / 255, green: 12 / 255, blue: 18 / 255)
        case (.dark, .standard, .elevated): RGB(red: 13 / 255, green: 19 / 255, blue: 28 / 255)
        case (.dark, .standard, .inspector): RGB(red: 5 / 255, green: 9 / 255, blue: 14 / 255)
        case (.dark, .increased, .canvas): RGB(red: 0, green: 0, blue: 0)
        case (.dark, .increased, .sidebar): RGB(red: 0, green: 0, blue: 0)
        case (.dark, .increased, .grouped): RGB(red: 5 / 255, green: 8 / 255, blue: 13 / 255)
        case (.dark, .increased, .elevated): RGB(red: 10 / 255, green: 15 / 255, blue: 22 / 255)
        case (.dark, .increased, .inspector): RGB(red: 0, green: 0, blue: 0)
        }
    }

    static func primaryActionRGB(
        appearance: Appearance,
        contrast: Contrast
    ) -> RGB {
        switch (appearance, contrast) {
        case (.light, .standard): RGB(red: 11 / 255, green: 103 / 255, blue: 232 / 255)
        case (.light, .increased): RGB(red: 0, green: 85 / 255, blue: 204 / 255)
        case (.dark, .standard): RGB(red: 20 / 255, green: 111 / 255, blue: 219 / 255)
        case (.dark, .increased): RGB(red: 11 / 255, green: 103 / 255, blue: 232 / 255)
        }
    }

    static func interactiveSkyRGB(
        appearance: Appearance,
        contrast: Contrast
    ) -> RGB {
        switch (appearance, contrast) {
        case (.light, .standard): RGB(red: 0, green: 109 / 255, blue: 184 / 255) // #006DB8
        case (.light, .increased): RGB(red: 0, green: 85 / 255, blue: 153 / 255) // #005599
        case (.dark, .standard): RGB(red: 102 / 255, green: 199 / 255, blue: 1) // #66C7FF
        case (.dark, .increased): RGB(red: 141 / 255, green: 215 / 255, blue: 1) // #8DD7FF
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

    private static func interactiveColor() -> Color {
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
            let rgb = interactiveSkyRGB(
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

    private static func surfaceColor(_ role: SurfaceRole) -> Color {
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
            let rgb = surfaceRGB(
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

enum StudioSurface {
    case content
    case grouped
    case elevated
    case inspector
}

struct StudioAccessibilityOverrides: Equatable, Sendable {
    var reduceMotion: Bool?
    var reduceTransparency: Bool?
    var increasedContrast: Bool?
    var differentiateWithoutColor: Bool?
    var voiceOver: Bool?

    static let none = Self()
}

private struct StudioAccessibilityOverridesKey: EnvironmentKey {
    static let defaultValue = StudioAccessibilityOverrides.none
}

extension EnvironmentValues {
    var studioAccessibilityOverrides: StudioAccessibilityOverrides {
        get { self[StudioAccessibilityOverridesKey.self] }
        set { self[StudioAccessibilityOverridesKey.self] = newValue }
    }
}

struct StudioWorkspaceBackground: View {
    var body: some View {
        StudioPalette.canvas
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct StudioSurfaceBackground: View {
    let surface: StudioSurface

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @Environment(\.studioAccessibilityOverrides) private var accessibilityOverrides

    private var reduceTransparency: Bool {
        accessibilityOverrides.reduceTransparency ?? systemReduceTransparency
    }

    private var increasedContrast: Bool {
        accessibilityOverrides.increasedContrast ?? (systemContrast == .increased)
    }

    private var fill: AnyShapeStyle {
        if surface == .content {
            return AnyShapeStyle(Color.clear)
        }
        if surface == .grouped {
            return AnyShapeStyle(StudioPalette.groupedSurface)
        }
        if reduceTransparency {
            return AnyShapeStyle(
                surface == .inspector
                    ? StudioPalette.inspectorSurface
                    : StudioPalette.elevatedSurface
            )
        }
        switch surface {
        case .content: return AnyShapeStyle(Color.clear)
        case .grouped: return AnyShapeStyle(StudioPalette.groupedSurface)
        case .elevated: return AnyShapeStyle(StudioPalette.elevatedSurface)
        case .inspector: return AnyShapeStyle(StudioPalette.inspectorSurface)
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
    let interactive: Bool

    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @Environment(\.studioAccessibilityOverrides) private var accessibilityOverrides

    private var reduceTransparency: Bool {
        accessibilityOverrides.reduceTransparency ?? systemReduceTransparency
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(StudioPalette.groupedSurface, in: shape)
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

struct StudioControlRoomGroupBoxStyle: GroupBoxStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.studioAccessibilityOverrides) private var accessibilityOverrides

    private var increasedContrast: Bool {
        accessibilityOverrides.increasedContrast ?? (systemContrast == .increased)
    }

    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: StudioSpacing.medium) {
            configuration.label
                .font(StudioTypography.groupTitle)
            configuration.content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(StudioSpacing.large)
        .background {
            RoundedRectangle(cornerRadius: StudioRadius.group, style: .continuous)
                .fill(colorScheme == .dark ? Color.black : StudioPalette.groupedSurface)
        }
        .overlay {
            RoundedRectangle(cornerRadius: StudioRadius.group, style: .continuous)
                .strokeBorder(
                    colorScheme == .dark
                        ? Color.white.opacity(increasedContrast ? 0.58 : 0.24)
                        : Color.black.opacity(increasedContrast ? 0.32 : 0.11),
                    lineWidth: increasedContrast ? 1.5 : 1
                )
        }
    }
}

/// High-contrast command chrome for the handful of global actions that must
/// remain immediately legible over an OLED canvas. The white surface stays
/// neutral; semantic ink communicates the action without turning the whole
/// button into a status-colored slab.
struct StudioPorcelainCommandButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.studioAccessibilityOverrides) private var accessibilityOverrides

    private var effectiveReduceMotion: Bool {
        accessibilityOverrides.reduceMotion ?? reduceMotion
    }

    private var effectiveReduceTransparency: Bool {
        accessibilityOverrides.reduceTransparency ?? reduceTransparency
    }

    private var increasedContrast: Bool {
        accessibilityOverrides.increasedContrast ?? (contrast == .increased)
    }

    private let shape = Capsule(style: .continuous)

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, StudioSpacing.medium)
            .frame(minHeight: 30)
            .background {
                if effectiveReduceTransparency {
                    shape.fill(Color.white.opacity(isEnabled ? 1 : 0.90))
                } else {
                    shape
                        .fill(Color.white.opacity(isEnabled ? 0.94 : 0.86))
                        .studioLiquidControl(
                            in: shape,
                            tint: Color.white.opacity(isEnabled ? 0.88 : 0.76),
                            interactive: isEnabled
                        )
                }
            }
            .overlay {
                shape.strokeBorder(
                    Color.white.opacity(increasedContrast ? 1 : 0.76),
                    lineWidth: increasedContrast ? 2 : 1
                )
            }
            .shadow(
                color: Color.black.opacity(isEnabled ? 0.18 : 0.10),
                radius: configuration.isPressed ? 1 : 4,
                y: configuration.isPressed ? 0 : 1
            )
            .scaleEffect(configuration.isPressed && !effectiveReduceMotion ? 0.975 : 1)
            .opacity(isEnabled ? 1 : 0.78)
            .animation(
                effectiveReduceMotion ? nil : .snappy(duration: 0.16, extraBounce: 0.02),
                value: configuration.isPressed
            )
    }
}

/// One native Liquid Glass capsule whose complete hit target responds to
/// hover and press. This is used for prominent commands that live beside
/// system glass controls but need an unmistakable full-control hover fill.
struct StudioLiquidGlassHoverButtonStyle: ButtonStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> Body {
        Body(configuration: configuration, tint: tint)
    }

    struct Body: View {
        let configuration: ButtonStyleConfiguration
        let tint: Color

        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.colorSchemeContrast) private var contrast
        @Environment(\.studioAccessibilityOverrides) private var accessibilityOverrides
        @State private var isHovered = false

        private let shape = Capsule(style: .continuous)

        private var effectiveReduceMotion: Bool {
            accessibilityOverrides.reduceMotion ?? reduceMotion
        }

        private var effectiveReduceTransparency: Bool {
            accessibilityOverrides.reduceTransparency ?? reduceTransparency
        }

        private var increasedContrast: Bool {
            accessibilityOverrides.increasedContrast ?? (contrast == .increased)
        }

        private var isEmphasized: Bool {
            isEnabled && (isHovered || configuration.isPressed)
        }

        private var disabledFill: Color {
            Color.secondary.opacity(colorScheme == .dark ? 0.10 : 0.06)
        }

        private var disabledGlassTint: Color {
            Color.secondary.opacity(colorScheme == .dark ? 0.12 : 0.08)
        }

        private var borderColor: Color {
            if !isEnabled {
                return Color.secondary.opacity(increasedContrast ? 0.72 : 0.22)
            }
            return isEmphasized
                ? tint.opacity(increasedContrast ? 1 : 0.72)
                : Color.primary.opacity(increasedContrast ? 0.52 : 0.16)
        }

        var body: some View {
            configuration.label
                .padding(.horizontal, StudioSpacing.medium)
                .frame(minHeight: 32)
                .foregroundStyle(isEnabled ? Color.primary : Color.secondary)
                .background {
                    if effectiveReduceTransparency {
                        shape.fill(
                            !isEnabled
                                ? disabledFill
                                : isEmphasized
                                ? tint.opacity(colorScheme == .dark ? 0.36 : 0.24)
                                : StudioPalette.groupedSurface
                        )
                    } else if #available(macOS 26.0, *) {
                        shape
                            .fill(
                                !isEnabled
                                    ? disabledFill
                                    : isEmphasized ? tint.opacity(0.08) : Color.clear
                            )
                            .glassEffect(
                                .regular
                                    .tint(
                                        !isEnabled
                                            ? disabledGlassTint
                                            : isEmphasized
                                            ? tint.opacity(colorScheme == .dark ? 0.46 : 0.34)
                                            : Color.white.opacity(colorScheme == .dark ? 0.08 : 0.18)
                                    )
                                    .interactive(isEnabled),
                                in: shape
                            )
                    } else {
                        shape
                            .fill(
                                !isEnabled
                                    ? disabledFill
                                    : isEmphasized
                                    ? tint.opacity(colorScheme == .dark ? 0.30 : 0.20)
                                    : Color.primary.opacity(0.04)
                            )
                            .background(.regularMaterial, in: shape)
                    }
                }
                .overlay {
                    shape.strokeBorder(
                        borderColor,
                        lineWidth: increasedContrast ? 2 : 1
                    )
                }
                .contentShape(shape)
                .scaleEffect(
                    configuration.isPressed && !effectiveReduceMotion ? 0.975 : 1
                )
                .onHover { isHovered = $0 }
                .animation(
                    effectiveReduceMotion
                        ? nil
                        : .snappy(duration: 0.16, extraBounce: 0.02),
                    value: isHovered
                )
                .animation(
                    effectiveReduceMotion
                        ? nil
                        : .snappy(duration: 0.12, extraBounce: 0.01),
                    value: configuration.isPressed
                )
        }
    }
}

struct StudioSidebarChromeSurface: View {
    var tintOpacity: Double = 0.76

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.studioAccessibilityOverrides) private var accessibilityOverrides

    private var effectiveReduceTransparency: Bool {
        accessibilityOverrides.reduceTransparency ?? reduceTransparency
    }

    var body: some View {
        Rectangle()
            .fill(effectiveReduceTransparency ? AnyShapeStyle(StudioPalette.sidebarSurface) : AnyShapeStyle(.ultraThinMaterial))
            .overlay {
                StudioPalette.sidebarSurface
                    .opacity(effectiveReduceTransparency ? 1 : tintOpacity)
            }
            .accessibilityHidden(true)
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
        HStack(spacing: StudioSpacing.small) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 0) {
                Text(StudioBrand.displayName)
                    .font(.headline)

                Text("Version \(buildInfo.version)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(StudioBrand.displayName), version \(buildInfo.version)")
        .accessibilityIdentifier("sidebar.brand")
    }
}

struct StudioSidebarSectionHeader: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(nil)
            .accessibilityAddTraits(.isHeader)
    }
}

struct StudioSidebarRowBackground: View {
    let state: StudioSidebarRowVisualState

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.studioAccessibilityOverrides) private var accessibilityOverrides

    private var effectiveReduceMotion: Bool {
        accessibilityOverrides.reduceMotion ?? reduceMotion
    }

    private var effectiveReduceTransparency: Bool {
        accessibilityOverrides.reduceTransparency ?? reduceTransparency
    }

    private var increasedContrast: Bool {
        accessibilityOverrides.increasedContrast ?? (colorSchemeContrast == .increased)
    }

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
                if effectiveReduceTransparency {
                    shape
                        .fill(StudioPalette.interactiveTiffany.opacity(0.20))
                        .overlay {
                            shape.strokeBorder(
                                StudioPalette.interactiveTiffany.opacity(0.62),
                                lineWidth: increasedContrast ? 1.5 : 1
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
                if effectiveReduceTransparency {
                    shape
                        .fill(
                            StudioPalette.activeBlue.opacity(
                                colorScheme == .dark ? 0.30 : 0.15
                            )
                        )
                        .overlay {
                            shape.strokeBorder(
                                StudioPalette.activeBlue.opacity(
                                    increasedContrast ? 1 : 0.82
                                ),
                                lineWidth: increasedContrast ? 2 : 1.25
                            )
                        }
                } else {
                    shape
                        .fill(StudioPalette.activeBlue.opacity(0.08))
                        .studioLiquidControl(
                            in: shape,
                            tint: StudioPalette.activeBlue.opacity(
                                colorScheme == .dark ? 0.34 : 0.24
                            ),
                            interactive: true
                        )
                        .overlay {
                            shape.strokeBorder(
                                StudioPalette.interactiveTiffany.opacity(
                                    increasedContrast ? 0.96 : 0.68
                                ),
                                lineWidth: increasedContrast ? 2 : 1
                            )
                        }
                }
            }
        }
        .animation(
            effectiveReduceMotion ? nil : .snappy(duration: 0.18, extraBounce: 0.03),
            value: state
        )
        .accessibilityHidden(true)
    }
}

/// Selection treatment for dense workspace collections. Unlike navigation
/// chrome, a selected content row keeps its semantic text and status colors;
/// blue is therefore expressed as a bounded tint and outline instead of a
/// full-color slab. This also avoids applying glass to every scrolling row.
struct StudioContentRowBackground: View {
    let state: StudioSidebarRowVisualState

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.studioAccessibilityOverrides) private var accessibilityOverrides

    private var effectiveReduceMotion: Bool {
        accessibilityOverrides.reduceMotion ?? reduceMotion
    }

    private var increasedContrast: Bool {
        accessibilityOverrides.increasedContrast ?? (colorSchemeContrast == .increased)
    }

    private let shape = RoundedRectangle(
        cornerRadius: StudioRadius.group,
        style: .continuous
    )

    var body: some View {
        Group {
            switch state {
            case .inactive:
                Color.clear
            case .hovered:
                shape
                    .fill(
                        StudioPalette.interactiveTiffany.opacity(
                            colorScheme == .dark ? 0.10 : 0.08
                        )
                    )
                    .overlay {
                        shape.strokeBorder(
                            StudioPalette.interactiveTiffany.opacity(
                                increasedContrast ? 0.82 : 0.42
                            ),
                            lineWidth: increasedContrast ? 1.5 : 1
                        )
                    }
            case .selected:
                shape
                    .fill(
                        StudioPalette.activeBlue.opacity(
                            colorScheme == .dark ? 0.17 : 0.10
                        )
                    )
                    .overlay {
                        shape.strokeBorder(
                            StudioPalette.activeBlue.opacity(
                                increasedContrast ? 0.98 : 0.76
                            ),
                            lineWidth: increasedContrast ? 2 : 1.25
                        )
                    }
                    .overlay(alignment: .leading) {
                        Capsule(style: .continuous)
                            .fill(StudioPalette.activeBlue)
                            .frame(width: 3)
                            .padding(.vertical, StudioSpacing.small)
                    }
            }
        }
        .animation(
            effectiveReduceMotion ? nil : .snappy(duration: 0.18, extraBounce: 0.02),
            value: state
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct StudioSectionHeader: View {
    let title: String
    let subtitle: String?
    var actionTitle: String?
    var actionAccessibilityIdentifier: String?
    var actionAvailability: StudioControlAvailability?
    var action: (() -> Void)?

    init(
        _ title: String,
        subtitle: String? = nil,
        actionTitle: String? = nil,
        actionAccessibilityIdentifier: String? = nil,
        actionAvailability: StudioControlAvailability? = nil,
        action: (() -> Void)? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.actionTitle = actionTitle
        self.actionAccessibilityIdentifier = actionAccessibilityIdentifier
        self.actionAvailability = actionAvailability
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
            let availability = actionAvailability ?? .enabled(actionTitle)
            let button = Button(actionTitle, action: action)
                .buttonStyle(.borderless)
                .studioControlAvailability(availability)
            if let actionAccessibilityIdentifier {
                button.accessibilityIdentifier(actionAccessibilityIdentifier)
            } else {
                button
            }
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(countAccessibilityLabel). \(subtitle)")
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
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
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
    var actionAvailability: StudioControlAvailability? = nil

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
        .background {
            RoundedRectangle(cornerRadius: StudioRadius.group, style: .continuous)
                .fill(StudioPalette.groupedSurface)
                .overlay {
                    RoundedRectangle(cornerRadius: StudioRadius.group, style: .continuous)
                        .fill(tint.opacity(0.07))
                }
        }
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
                    // Notices sit on a semantic tinted fill. Secondary label
                    // color can become borderline against cyan/amber/rose in
                    // Dark appearance; caption sizing already communicates
                    // the hierarchy without sacrificing readable contrast.
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var actionButton: some View {
        if let actionTitle, let action {
            let availability = actionAvailability ?? .enabled(actionTitle)
            let button = Button(actionTitle, action: action)
                .studioControlAvailability(availability)
            if let actionAccessibilityIdentifier {
                button
                    .accessibilityIdentifier(actionAccessibilityIdentifier)
            } else {
                button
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(value)")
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

struct StudioEmptyState: View {
    let symbol: String
    let title: String
    let detail: String
    var actionTitle: String?
    var action: (() -> Void)?
    var actionAccessibilityIdentifier: String? = nil
    var actionAvailability: StudioControlAvailability? = nil

    var body: some View {
        VStack(spacing: StudioSpacing.medium) {
            Image(systemName: symbol)
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(StudioPalette.cyan)
                .symbolRenderingMode(.monochrome)
                .accessibilityHidden(true)
            Text(title).font(StudioTypography.sectionTitle)
            Text(detail)
                .font(StudioTypography.body)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            if let actionTitle, let action {
                let availability = actionAvailability ?? .enabled(actionTitle)
                let button = Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .tint(StudioPalette.primaryAction)
                    .studioControlAvailability(availability)
                if let actionAccessibilityIdentifier {
                    button.accessibilityIdentifier(actionAccessibilityIdentifier)
                } else {
                    button
                }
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

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(alignment: .top, spacing: StudioSpacing.medium) {
            Image(systemName: symbol)
                .symbolRenderingMode(.monochrome)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(
                    colorScheme == .dark
                        ? Color.white.opacity(0.86)
                        : StudioPalette.activeBlue
                )
                .frame(width: 22, height: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(StudioTypography.screenTitle)
                Text(subtitle)
                    .font(StudioTypography.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: StudioSpacing.medium)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(subtitle)
        .accessibilityIdentifier(accessibilityIdentifier)
    }
}

struct StudioServerToggle: View {
    @Environment(StudioAppModel.self) private var model
    var fillsWidth = false
    var minimumWidth: CGFloat = 116
    var usesSystemToolbarStyle = false

    private var accent: StudioServerActionAccent {
        .resolve(
            status: model.shellStatus,
            isCommandRunning: model.isServerCommandRunning
        )
    }

    private var title: String {
        guard model.isServerCommandRunning else { return model.serverToggleTitle }
        return model.shouldOfferServerStop ? "Stopping…" : "Starting…"
    }

    private var button: some View {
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
    }

    @ViewBuilder
    private var styledButton: some View {
        if usesSystemToolbarStyle {
            // A ToolbarItem is composited into the window's shared Liquid
            // Glass chrome by AppKit/SwiftUI. Keep the standard button
            // treatment here so the toolbar owns one coherent glass layer.
            button
        } else {
            button.buttonStyle(StudioPorcelainCommandButtonStyle())
        }
    }

    var body: some View {
        styledButton
        .controlSize(.regular)
        .foregroundStyle(accent.commandColor)
        .studioControlAvailability(model.serverControlAvailability)
        .accessibilityLabel(
            model.isServerCommandRunning
                ? "Server command in progress"
                : model.shouldOfferServerStop ? "Stop PXE server" : "Start PXE server"
        )
        .accessibilityValue(model.shellStatus.title)
        .accessibilityHint(model.serverToggleHelp)
    }
}

enum StudioServerActionAccent: Equatable {
    case idle
    case transitioning
    case running
    case attention

    static func resolve(
        status: StudioShellStatus,
        isCommandRunning: Bool
    ) -> Self {
        if isCommandRunning { return .transitioning }

        return switch status {
        case .offline: .idle
        case .starting, .stopping: .transitioning
        case .online: .running
        case .disconnected, .stale, .attention: .attention
        }
    }

    /// The command is printed on neutral glass: color communicates the action
    /// or attention state without turning the whole toolbar control into a
    /// saturated status badge.
    var commandColor: Color {
        let rgb = commandRGB
        return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    var commandRGB: StudioPalette.RGB {
        switch self {
        case .idle: StudioPalette.accessibleActiveFillRGB
        case .transitioning:
            StudioPalette.semanticRGB(.cyan, appearance: .light, contrast: .standard)
        case .running:
            StudioPalette.semanticRGB(.rose, appearance: .light, contrast: .standard)
        case .attention:
            StudioPalette.semanticRGB(.amber, appearance: .light, contrast: .standard)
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
        .buttonStyle(StudioPorcelainCommandButtonStyle())
        .controlSize(.regular)
        .foregroundStyle(Color(
            red: StudioPalette.accessibleActiveFillRGB.red,
            green: StudioPalette.accessibleActiveFillRGB.green,
            blue: StudioPalette.accessibleActiveFillRGB.blue
        ))
        .studioControlAvailability(model.diagnosticsControlAvailability)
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
        let statusColor = isLive ? StudioPalette.mint : Color.primary.opacity(0.72)

        ZStack {
            Circle()
                // The ring is part of the combined visual status element. A
                // low-opacity decorative stroke fails contrast even when its
                // semantic child is AX-hidden, so keep both marks legible.
                .strokeBorder(statusColor, lineWidth: 1)
                .frame(width: 10, height: 10)
            Circle()
                .fill(statusColor)
                .frame(width: 6, height: 6)
        }
        .accessibilityHidden(true)
    }
}
