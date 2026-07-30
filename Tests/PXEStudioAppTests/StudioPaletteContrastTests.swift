import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Studio semantic palette contrast")
struct StudioPaletteContrastTests {
    private let lightSurface = StudioPalette.RGB(red: 1, green: 1, blue: 1)
    private let darkSurface = StudioPalette.RGB(red: 0.14, green: 0.14, blue: 0.14)

    @Test("semantic text meets WCAG AA on light and dark surfaces")
    func semanticTextContrast() {
        for appearance in StudioPalette.Appearance.allCases {
            for contrast in StudioPalette.Contrast.allCases {
                for role in StudioPalette.SemanticRole.allCases {
                    let foreground = StudioPalette.semanticRGB(
                        role,
                        appearance: appearance,
                        contrast: contrast
                    )
                    let ratio = contrastRatio(foreground, surface(for: appearance))

                    #expect(
                        ratio >= 4.5,
                        "\(role) was \(ratio):1 in \(appearance), \(contrast) contrast"
                    )
                }
            }
        }
    }

    @Test("status text meets WCAG AA on its tinted surface")
    func statusTextContrast() {
        for appearance in StudioPalette.Appearance.allCases {
            for contrast in StudioPalette.Contrast.allCases {
                for role in StudioPalette.SemanticRole.allCases {
                    let foreground = StudioPalette.semanticRGB(
                        role,
                        appearance: appearance,
                        contrast: contrast
                    )
                    let background = foreground.blended(
                        over: surface(for: appearance),
                        opacity: 0.105
                    )
                    let ratio = contrastRatio(foreground, background)

                    #expect(
                        ratio >= 4.5,
                        "\(role) status text was \(ratio):1 in \(appearance), \(contrast) contrast"
                    )
                }
            }
        }
    }

    @Test("semantic symbols meet WCAG non-text contrast")
    func semanticSymbolContrast() {
        for appearance in StudioPalette.Appearance.allCases {
            for contrast in StudioPalette.Contrast.allCases {
                for role in StudioPalette.SemanticRole.allCases {
                    let foreground = StudioPalette.semanticRGB(
                        role,
                        appearance: appearance,
                        contrast: contrast
                    )
                    let ratio = contrastRatio(foreground, surface(for: appearance))

                    #expect(
                        ratio >= 3,
                        "\(role) symbol was \(ratio):1 in \(appearance), \(contrast) contrast"
                    )
                }
            }
        }
    }

    @Test("Increased Contrast never weakens semantic contrast")
    func increasedContrastIsStronger() {
        for appearance in StudioPalette.Appearance.allCases {
            for role in StudioPalette.SemanticRole.allCases {
                let background = surface(for: appearance)
                let standard = StudioPalette.semanticRGB(
                    role,
                    appearance: appearance,
                    contrast: .standard
                )
                let increased = StudioPalette.semanticRGB(
                    role,
                    appearance: appearance,
                    contrast: .increased
                )

                #expect(
                    contrastRatio(increased, background) >= contrastRatio(standard, background),
                    "\(role) became less distinct in \(appearance) Increased Contrast"
                )
            }
        }
    }

    @Test("prominent action fill supports a white label and visible boundary")
    func prominentActionContrast() {
        let white = StudioPalette.RGB(red: 1, green: 1, blue: 1)
        for appearance in StudioPalette.Appearance.allCases {
            for contrast in StudioPalette.Contrast.allCases {
                let fill = StudioPalette.primaryActionRGB(
                    appearance: appearance,
                    contrast: contrast
                )
                #expect(
                    contrastRatio(white, fill) >= 4.5,
                    "Primary action white-label contrast failed in \(appearance), \(contrast)"
                )
                #expect(
                    contrastRatio(fill, surface(for: appearance)) >= 3,
                    "Primary action boundary contrast failed in \(appearance), \(contrast)"
                )
            }
        }
    }

    private func surface(for appearance: StudioPalette.Appearance) -> StudioPalette.RGB {
        switch appearance {
        case .light: lightSurface
        case .dark: darkSurface
        }
    }

    private func contrastRatio(_ first: StudioPalette.RGB, _ second: StudioPalette.RGB) -> Double {
        let lighter = max(relativeLuminance(first), relativeLuminance(second))
        let darker = min(relativeLuminance(first), relativeLuminance(second))
        return (lighter + 0.05) / (darker + 0.05)
    }

    private func relativeLuminance(_ color: StudioPalette.RGB) -> Double {
        0.2126 * linearized(color.red)
            + 0.7152 * linearized(color.green)
            + 0.0722 * linearized(color.blue)
    }

    private func linearized(_ component: Double) -> Double {
        if component <= 0.04045 {
            return component / 12.92
        }
        return pow((component + 0.055) / 1.055, 2.4)
    }
}
