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

    @Test("semantic status text remains readable on every workspace surface")
    func semanticStatusOnWorkspaceSurfaces() {
        for appearance in StudioPalette.Appearance.allCases {
            for contrast in StudioPalette.Contrast.allCases {
                for surfaceRole in StudioPalette.SurfaceRole.allCases {
                    let surface = StudioPalette.surfaceRGB(
                        surfaceRole,
                        appearance: appearance,
                        contrast: contrast
                    )
                    for semanticRole in StudioPalette.SemanticRole.allCases {
                        let foreground = StudioPalette.semanticRGB(
                            semanticRole,
                            appearance: appearance,
                            contrast: contrast
                        )
                        let statusSurface = foreground.blended(over: surface, opacity: 0.105)
                        #expect(
                            contrastRatio(foreground, statusSurface) >= 4.5,
                            "\(semanticRole) status text failed on \(surfaceRole) in \(appearance), \(contrast)"
                        )
                    }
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

    @Test("approved 2027 interaction colors remain exact and appearance-safe")
    func approvedInteractionColors() {
        #expect(StudioPalette.interactiveSkyRGB(
            appearance: .dark,
            contrast: .standard
        ) == .init(
            red: 102.0 / 255.0,
            green: 199.0 / 255.0,
            blue: 1
        ))
        #expect(StudioPalette.interactiveSkyRGB(
            appearance: .light,
            contrast: .standard
        ) == .init(
            red: 0,
            green: 109.0 / 255.0,
            blue: 184.0 / 255.0
        ))
        #expect(StudioPalette.activeBlueRGB == .init(
            red: 22.0 / 255.0,
            green: 114.0 / 255.0,
            blue: 249.0 / 255.0
        ))
        #expect(contrastRatio(
            StudioPalette.accessibleActiveFillRGB,
            .init(red: 1, green: 1, blue: 1)
        ) >= 4.5)
        for appearance in StudioPalette.Appearance.allCases {
            for contrast in StudioPalette.Contrast.allCases {
                #expect(contrastRatio(
                    StudioPalette.interactiveSkyRGB(
                        appearance: appearance,
                        contrast: contrast
                    ),
                    surface(for: appearance)
                ) >= 4.5)
            }
        }
        #expect(contrastRatio(
            StudioPalette.runningActionRGB,
            .init(red: 1, green: 1, blue: 1)
        ) >= 4.5)
    }

    @Test("server action tint never claims unverified online health")
    func serverActionAccent() {
        #expect(StudioServerActionAccent.resolve(
            status: .offline,
            isCommandRunning: false
        ) == .idle)
        #expect(StudioServerActionAccent.resolve(
            status: .starting,
            isCommandRunning: false
        ) == .transitioning)
        #expect(StudioServerActionAccent.resolve(
            status: .stopping,
            isCommandRunning: false
        ) == .transitioning)
        #expect(StudioServerActionAccent.resolve(
            status: .online,
            isCommandRunning: false
        ) == .running)
        #expect(StudioServerActionAccent.resolve(
            status: .stale,
            isCommandRunning: false
        ) == .attention)
        #expect(StudioServerActionAccent.resolve(
            status: .disconnected,
            isCommandRunning: false
        ) == .attention)
        #expect(StudioServerActionAccent.resolve(
            status: .attention,
            isCommandRunning: false
        ) == .attention)
        #expect(StudioServerActionAccent.resolve(
            status: .offline,
            isCommandRunning: true
        ) == .transitioning)
    }

    @Test("server and checks controls use accessible label colors for every appearance")
    func prominentControlStateContrast() {
        let porcelain = StudioPalette.RGB(red: 1, green: 1, blue: 1)
        for appearance in StudioPalette.Appearance.allCases {
            for contrast in StudioPalette.Contrast.allCases {
                for accent in [
                    StudioServerActionAccent.idle,
                    .transitioning,
                    .running,
                    .attention,
                ] {
                    #expect(
                        contrastRatio(accent.commandRGB, porcelain) >= 4.5,
                        "Porcelain command ink failed for \(accent)"
                    )
                }

                #expect(
                    contrastRatio(
                        StudioPalette.accessibleActiveFillRGB,
                        porcelain
                    ) >= 4.5,
                    "Run Checks contrast failed in \(appearance), \(contrast)"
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
