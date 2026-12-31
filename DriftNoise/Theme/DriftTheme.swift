import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

enum DriftTheme {
    static let tabTopSpacing: CGFloat = 8

    static let pink = Color(red: 0.96, green: 0.65, blue: 0.72)
    static let sage = Color(red: 0.52, green: 0.82, blue: 0.69)
    static let amber = Color(red: 0.84, green: 0.64, blue: 0.42)
    static let violet = Color(red: 0.63, green: 0.57, blue: 0.90)

    // Lavender is the interaction color. Sound colors still identify individual layers.
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.89, green: 0.78, blue: 1, alpha: 1)
            : UIColor(red: 0.45, green: 0.26, blue: 0.56, alpha: 1)
    })
    static let onAccent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.14, green: 0.09, blue: 0.18, alpha: 1)
            : .white
    })
    static let violetLabel = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.74, green: 0.68, blue: 1, alpha: 1)
            : UIColor(red: 0.37, green: 0.26, blue: 0.66, alpha: 1)
    })

    static let background = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.055, green: 0.051, blue: 0.082, alpha: 1)
            : UIColor(red: 0.969, green: 0.961, blue: 0.98, alpha: 1)
    })

    static let surface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.125, green: 0.118, blue: 0.161, alpha: 1)
            : UIColor.white
    })

    static let secondarySurface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.202, green: 0.192, blue: 0.251, alpha: 1)
            : UIColor(red: 0.922, green: 0.902, blue: 0.949, alpha: 1)
    })

    // Keep captions readable over both the base surface and tinted playback controls.
    static let subtle = Color(uiColor: UIColor { traits in
        if traits.accessibilityContrast == .high { return .label }
        return traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.769, green: 0.749, blue: 0.824, alpha: 1)
            : UIColor(red: 0.374, green: 0.345, blue: 0.422, alpha: 1)
    })
    static let hairline = Color(uiColor: UIColor { traits in
        let dark = traits.userInterfaceStyle == .dark
        let opacity: CGFloat = traits.accessibilityContrast == .high ? 0.46 : (dark ? 0.19 : 0.11)
        return UIColor(white: dark ? 1 : 0, alpha: opacity)
    })
    static let panelSheen = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.037) : .clear
    })
    static let panelHighlight = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.18)
            : UIColor(white: 0.1, alpha: 0.07)
    })

    /// Keep each sound's pastel fill while giving its small glyph enough contrast on white.
    static func symbolColor(_ tint: Color) -> Color {
        Color(uiColor: UIColor { traits in
            let accent = UIColor(tint).resolvedColor(with: traits)
            guard traits.userInterfaceStyle == .light else { return accent }
            var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
            guard accent.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
            else { return .label }
            return UIColor(hue: hue, saturation: min(1, saturation * 1.55),
                           brightness: brightness * 0.63, alpha: alpha)
        })
    }

    static let primaryActionBackground = accent
    static let primaryActionForeground = onAccent
    static let errorLabel = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1, green: 0.61, blue: 0.64, alpha: 1)
            : UIColor(red: 0.67, green: 0.14, blue: 0.2, alpha: 1)
    })
    static let trackHighlight = Color(uiColor: UIColor { traits in
        guard traits.userInterfaceStyle == .dark else { return .clear }
        return UIColor(white: 1, alpha: traits.accessibilityContrast == .high ? 0.34 : 0.17)
    })
}

struct DriftBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(DriftTheme.background.ignoresSafeArea())
            .tint(DriftTheme.accent)
    }
}

extension View {
    func driftBackground() -> some View { modifier(DriftBackground()) }

    func driftSliderTrack() -> some View {
        background {
            Capsule().fill(DriftTheme.trackHighlight)
                .frame(height: 4)
                .padding(.horizontal, 4)
                .allowsHitTesting(false)
        }
    }

    func driftPanel(radius: CGFloat, tint: Color = .clear) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background {
            shape.fill(DriftTheme.surface)
                .shadow(color: .black.opacity(0.055), radius: 7, y: 3)
            shape.fill(LinearGradient(colors: [DriftTheme.panelSheen, .clear],
                                      startPoint: .top, endPoint: .bottom))
            shape.fill(LinearGradient(
                colors: [tint.opacity(0.125), tint.opacity(0.035), .clear],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ))
            shape.strokeBorder(
                LinearGradient(colors: [DriftTheme.panelHighlight, DriftTheme.hairline.opacity(0.6)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: 0.75
            )
        }
    }

    func driftPlaybackFooter() -> some View {
        background(DriftTheme.surface)
            .overlay(alignment: .top) { Divider() }
    }

    /// Presented pages retain a compact title and their dismissal controls.
    func driftNavigationTitle(_ title: String) -> some View {
        navigationTitle(Text(title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DriftTheme.background, for: .navigationBar)
    }

    func driftSettingsList() -> some View {
        listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .listSectionSpacing(18)
            .environment(\.defaultMinListRowHeight, 52)
            .driftBackground()
    }

    func driftSettingsSection() -> some View {
        listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
            .listRowBackground(DriftTheme.surface)
            .listRowSeparatorTint(DriftTheme.hairline)
    }
}
