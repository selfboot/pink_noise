import SwiftUI

/// Shared by the sound library, saved scenes and playback controls.
struct SoundThumbnail: View {
    let source: SoundSource?
    var size: CGFloat = 46

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        Group {
            switch source {
            case .ambient(let kind):
                AmbientSceneArtwork(kind: kind)
            case .noise(let kind):
                NoiseWaveArtwork(style: .style(for: kind), height: size * 0.94)
            case .unavailable, nil:
                DriftTheme.secondarySurface
                    .overlay { Image(systemName: "speaker.slash").foregroundStyle(DriftTheme.subtle) }
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(DriftTheme.hairline, lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}

struct NoiseWaveStyle {
    let pale: Color
    let base: Color
    let wave: Color
    let shade: Color
    let ink: Color
    let night: Color
    let phase: Double
    let cycles: Double

    private init(_ pale: UInt32, _ base: UInt32, _ wave: UInt32, _ shade: UInt32,
                 _ ink: UInt32, _ night: UInt32, phase: Double, cycles: Double) {
        self.pale = Color(hex: pale)
        self.base = Color(hex: base)
        self.wave = Color(hex: wave)
        self.shade = Color(hex: shade)
        self.ink = Color(hex: ink)
        self.night = Color(hex: night)
        self.phase = phase
        self.cycles = cycles
    }

    static func style(for kind: NoiseKind) -> Self {
        switch kind {
        case .white: .init(0xE4EFFF, 0xCCDFF9, 0x6D9CD9, 0x365989, 0x1F3E69, 0x283F66, phase: -0.19, cycles: 1.18)
        case .pink:  .init(0xFFE4EB, 0xF9C8D9, 0xE5729B, 0x913B5D, 0x6C2543, 0x602844, phase: 0.27, cycles: 0.99)
        case .brown: .init(0xFBE9D5, 0xF5D1AC, 0xCB8852, 0x784725, 0x633618, 0x553622, phase: 0.54, cycles: 0.76)
        case .green: .init(0xD9F4E9, 0xBCEBD7, 0x52B58C, 0x205F47, 0x184733, 0x194A3D, phase: -0.01, cycles: 1.15)
        case .grey:  .init(0xE8EBF3, 0xD0D6E2, 0x8796AD, 0x49546C, 0x30394F, 0x34384B, phase: 0.31, cycles: 0.95)
        case .blue:  .init(0xE5E4FF, 0xCCCBF9, 0x807ADE, 0x4A449D, 0x39357B, 0x363470, phase: 0.07, cycles: 1.42)
        }
    }
}

struct NoiseWaveArtwork: View {
    @Environment(\.colorScheme) private var scheme
    let style: NoiseWaveStyle
    let height: CGFloat

    var body: some View {
        let dark = scheme == .dark
        ZStack(alignment: .bottom) {
            if dark {
                style.night
                    .overlay(LinearGradient(colors: [.clear, .black.opacity(0.14)],
                                            startPoint: .topLeading, endPoint: .bottomTrailing))
            } else {
                LinearGradient(colors: [style.pale, style.base],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            EllipticalGradient(
                colors: [.white.opacity(dark ? 0.06 : 0.56), .clear],
                center: .topLeading, endRadiusFraction: 1
            )
            Canvas { context, size in
                // Static ribbons only. Their shape varies with the noise, never with playback time.
                context.scaleBy(x: size.width / 170, y: size.height / 50)
                let fill = GraphicsContext.Shading.linearGradient(
                    Gradient(colors: [style.wave.opacity(0.3), style.wave, style.base]),
                    startPoint: .zero, endPoint: CGPoint(x: 145, y: 50)
                )
                for (index, opacity) in [0.44, 0.75, 0.94].enumerated() {
                    var area = contour(layer: Double(index), offset: 0)
                    area.addLine(to: CGPoint(x: 170, y: 51))
                    area.addLine(to: CGPoint(x: 0, y: 51))
                    area.closeSubpath()
                    context.opacity = opacity
                    context.fill(area, with: fill)
                    context.opacity = index == 1 ? 0.22 : 0.54
                    let line = index == 1 ? style.shade : Color.white
                    for thread in 0..<12 {
                        let curve = contour(layer: Double(index), offset: Double(thread) / 11)
                        context.stroke(curve, with: .color(line), lineWidth: 0.47)
                    }
                }
            }
            .frame(height: height)
            .opacity(dark ? 0.74 : 1)
        }
        .accessibilityHidden(true)
    }

    private func contour(layer: Double, offset: Double) -> Path {
        var path = Path()
        for x in stride(from: 0, through: 170, by: 2) {
            let u = Double(x) / 170
            let angle = (u * style.cycles + style.phase) * 2 * .pi
            var y = 22 + 5 * (layer + offset)
            y += sin(angle + 0.99 * layer + offset * 1.48) * (9 + 3 * u)
            y += 1.96 * cos(2.22 * angle + layer + offset)
            y += 4 * sin(u * 4 + 0.25 * layer + offset * 3)
            let point = CGPoint(x: Double(x), y: y)
            if x == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}
