import SwiftUI

enum DriftTheme {
    static let pink = Color(red: 0.96, green: 0.65, blue: 0.72)
    static let sage = Color(red: 0.52, green: 0.82, blue: 0.69)
    static let amber = Color(red: 0.84, green: 0.64, blue: 0.42)
    static let violet = Color(red: 0.63, green: 0.57, blue: 0.90)

    /// Pink used for controls and text. The light appearance needs a deeper
    /// value than the decorative pastel so actions never look disabled.
    static let actionPink = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.96, green: 0.65, blue: 0.72, alpha: 1)
            : UIColor(red: 0.72, green: 0.31, blue: 0.42, alpha: 1)
    })

    static let primaryActionBackground = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.965, green: 0.961, blue: 0.949, alpha: 1)
            : UIColor(red: 0.055, green: 0.063, blue: 0.09, alpha: 1)
    })

    static let primaryActionForeground = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.035, green: 0.043, blue: 0.075, alpha: 1)
            : UIColor.white
    })

    static let background = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.027, green: 0.035, blue: 0.071, alpha: 1)
            : UIColor(red: 0.953, green: 0.945, blue: 0.925, alpha: 1)
    })

    static let surface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.09, green: 0.11, blue: 0.17, alpha: 1)
            : UIColor.white
    })

    static let secondarySurface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.125, green: 0.149, blue: 0.22, alpha: 1)
            : UIColor(red: 0.91, green: 0.90, blue: 0.88, alpha: 1)
    })

    static let subtle = Color(uiColor: .secondaryLabel)
    static let hairline = Color.primary.opacity(0.10)
}

struct DriftBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(DriftTheme.background.ignoresSafeArea())
            .tint(DriftTheme.actionPink)
    }
}

extension View {
    func driftBackground() -> some View { modifier(DriftBackground()) }
}
