import SwiftUI

/// Shared hover/selection surface for image and profile rows. Content is
/// deliberately rendered by the caller after this background so labels and
/// symbols remain crisp above the material and tint layers.
struct StudioInteractiveGlassSurface: View {
    let isSelected: Bool
    let isHovered: Bool
    var cornerRadius: CGFloat = StudioRadius.group
    var showsBaseSurface = false

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    private var isEmphasized: Bool {
        showsBaseSurface || isSelected || isHovered
    }

    private var tint: Color {
        if isSelected { return StudioPalette.activeBlue.opacity(0.19) }
        if isHovered { return StudioPalette.interactiveTiffany.opacity(0.13) }
        return StudioPalette.indigo.opacity(0.04)
    }

    var body: some View {
        shape
            .fill(
                reduceTransparency
                    ? AnyShapeStyle(StudioPalette.workspacePanel)
                    : AnyShapeStyle(.thinMaterial)
            )
            .studioLiquidControl(in: shape, tint: tint, interactive: isSelected || isHovered)
            .overlay {
                shape.fill(
                    LinearGradient(
                        colors: isSelected
                            ? [
                                StudioPalette.activeBlue.opacity(0.27),
                                StudioPalette.interactiveTiffany.opacity(0.10),
                                .clear,
                            ]
                            : [StudioPalette.interactiveTiffany.opacity(isHovered ? 0.07 : 0), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
            }
            .overlay {
                shape.strokeBorder(
                    isSelected
                        ? StudioPalette.interactiveTiffany.opacity(contrast == .increased ? 0.88 : 0.56)
                        : StudioPalette.interactiveTiffany.opacity(isHovered ? 0.34 : 0.10),
                    lineWidth: contrast == .increased ? 1.5 : 1
                )
            }
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(StudioPalette.interactiveTiffany.opacity(isSelected ? 0.86 : 0))
                    .frame(width: 3)
                    .padding(.vertical, 9)
                    .padding(.leading, 5)
            }
            .opacity(isEmphasized ? 1 : 0)
            .animation(.snappy(duration: 0.18, extraBounce: 0.02), value: isSelected)
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .accessibilityHidden(true)
    }
}
