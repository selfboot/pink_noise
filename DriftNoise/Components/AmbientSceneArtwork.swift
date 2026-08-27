import SwiftUI

/// Photographic scene art with a code-drawn fallback. The same source image is
/// graded differently for light and dark appearance so cards remain legible,
/// while full-screen playback can reuse it without a second asset set.
struct AmbientSceneArtwork: View {
    @Environment(\.colorScheme) private var colorScheme
    let kind: AmbientKind

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                AmbientIllustratedScene(kind: kind)

                Image(kind.sceneAssetName)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                    .saturation(colorScheme == .dark ? 0.88 : 0.96)
                    .contrast(colorScheme == .dark ? 1.06 : 1.03)
                    .brightness(sceneBrightness)

                LinearGradient(
                    colors: colorScheme == .dark
                        ? [Color.black.opacity(0.06), kind.sceneColors.first?.opacity(0.07) ?? .clear, Color.black.opacity(0.14)]
                        : [Color.white.opacity(0.04), .clear, Color.black.opacity(0.08)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .accessibilityHidden(true)
    }

    private var sceneBrightness: Double {
        guard colorScheme == .dark else { return -0.01 }
        switch kind {
        case .train, .cabin, .campfire, .quietCafe, .warmLaundry: return 0.06
        case .airConditioner: return 0.04
        case .fan: return 0.02
        case .forestMorning: return -0.01
        case .rain, .thunder, .ocean, .wind, .summerNight, .forestStream: return -0.02
        }
    }
}

/// Native fallback kept behind each photo so a damaged or omitted asset never
/// leaves a blank scene in a release build.
private struct AmbientIllustratedScene: View {
    @Environment(\.colorScheme) private var colorScheme
    let kind: AmbientKind

    var body: some View {
        Canvas { context, size in
            let bounds = CGRect(origin: .zero, size: size)
            context.fill(
                Path(bounds),
                with: .linearGradient(
                    Gradient(colors: palette),
                    startPoint: .zero,
                    endPoint: CGPoint(x: size.width, y: size.height)
                )
            )
            switch kind {
            case .rain: drawRainScene(&context, size)
            case .thunder: drawThunderScene(&context, size)
            case .ocean: drawOceanScene(&context, size)
            case .wind: drawWindScene(&context, size)
            case .summerNight: drawWindScene(&context, size)
            case .forestStream: drawOceanScene(&context, size)
            case .campfire: drawCampfireScene(&context, size)
            case .forestMorning: drawWindScene(&context, size)
            case .fan: drawFanScene(&context, size)
            case .train: drawTrainScene(&context, size)
            case .cabin: drawCabinScene(&context, size)
            case .airConditioner: drawAirConditionerScene(&context, size)
            case .quietCafe: drawCafeScene(&context, size)
            case .warmLaundry: drawLaundryScene(&context, size)
            }
        }
        .drawingGroup(opaque: false, colorMode: .linear)
        .accessibilityHidden(true)
    }

    private var palette: [Color] {
        let dark = colorScheme == .dark
        switch kind {
        case .rain:
            return dark ? [Color(hex: 0x18283D), Color(hex: 0x385D72)] : [Color(hex: 0xA8CCDB), Color(hex: 0x547C96)]
        case .thunder:
            return dark ? [Color(hex: 0x111329), Color(hex: 0x494262)] : [Color(hex: 0xB8B5CE), Color(hex: 0x5B5878)]
        case .ocean:
            return dark ? [Color(hex: 0x063A50), Color(hex: 0x168A91)] : [Color(hex: 0xA0DFDA), Color(hex: 0x238C9E)]
        case .wind:
            return dark ? [Color(hex: 0x243D4B), Color(hex: 0x638488)] : [Color(hex: 0xD4E4DB), Color(hex: 0x6E9B98)]
        case .summerNight:
            return dark ? [Color(hex: 0x07191B), Color(hex: 0x31543A)] : [Color(hex: 0xA9C8B0), Color(hex: 0x31543A)]
        case .forestStream:
            return dark ? [Color(hex: 0x0B3330), Color(hex: 0x3A765F)] : [Color(hex: 0xB6DDD0), Color(hex: 0x3A765F)]
        case .campfire:
            return dark ? [Color(hex: 0x1C0C08), Color(hex: 0x8B3C19)] : [Color(hex: 0xF0C29A), Color(hex: 0x8B3C19)]
        case .forestMorning:
            return dark ? [Color(hex: 0x263B2D), Color(hex: 0x8A7945)] : [Color(hex: 0xE5D9A4), Color(hex: 0x66805D)]
        case .fan:
            return dark ? [Color(hex: 0x312B2A), Color(hex: 0x735B48)] : [Color(hex: 0xF2D9BA), Color(hex: 0xB8845E)]
        case .train:
            return dark ? [Color(hex: 0x151725), Color(hex: 0x713D2B)] : [Color(hex: 0xEAB98E), Color(hex: 0x784636)]
        case .cabin:
            return dark ? [Color(hex: 0x20314E), Color(hex: 0x755875)] : [Color(hex: 0xC8D8F2), Color(hex: 0x987BA0)]
        case .airConditioner:
            return dark ? [Color(hex: 0x10243A), Color(hex: 0x687985)] : [Color(hex: 0xD6E8F2), Color(hex: 0x7499AE)]
        case .quietCafe:
            return dark ? [Color(hex: 0x1D100B), Color(hex: 0x74411F)] : [Color(hex: 0xE9C69C), Color(hex: 0x9A6338)]
        case .warmLaundry:
            return dark ? [Color(hex: 0x22242A), Color(hex: 0x775738)] : [Color(hex: 0xE8D7BD), Color(hex: 0xA27B54)]
        }
    }

    private var ink: Color { colorScheme == .dark ? .white : Color.white.opacity(0.94) }
    private var shadow: Color { colorScheme == .dark ? .black.opacity(0.42) : .black.opacity(0.24) }

    private func drawRainScene(_ context: inout GraphicsContext, _ size: CGSize) {
        let skylineY = size.height * 0.49
        for index in 0..<7 {
            let width = size.width * (0.10 + CGFloat(index % 3) * 0.025)
            let x = CGFloat(index) * size.width / 6.5 - width * 0.15
            let height = size.height * (0.16 + CGFloat((index * 7) % 4) * 0.055)
            let rect = CGRect(x: x, y: skylineY - height, width: width, height: height)
            context.fill(Path(rect), with: .color(shadow))
            for row in 0..<2 {
                let window = CGRect(x: x + width * 0.22, y: rect.minY + 9 + CGFloat(row) * 14, width: 4, height: 6)
                context.fill(Path(roundedRect: window, cornerRadius: 1), with: .color(Color(hex: 0xF6D58A).opacity(0.75)))
            }
        }
        let sill = CGRect(x: 0, y: skylineY, width: size.width, height: size.height * 0.12)
        context.fill(Path(sill), with: .color(shadow.opacity(0.7)))
        var pane = Path()
        pane.move(to: CGPoint(x: size.width * 0.52, y: 0))
        pane.addLine(to: CGPoint(x: size.width * 0.52, y: skylineY))
        context.stroke(pane, with: .color(ink.opacity(0.20)), lineWidth: 2)
        for index in 0..<9 {
            let x = size.width * CGFloat((index * 31) % 97) / 100
            let y = size.height * CGFloat(8 + (index * 17) % 34) / 100
            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 3, height: 8)), with: .color(ink.opacity(0.38)))
        }
    }

    private func drawThunderScene(_ context: inout GraphicsContext, _ size: CGSize) {
        for index in 0..<4 {
            let rect = CGRect(
                x: size.width * CGFloat(0.05 + Double(index) * 0.22),
                y: size.height * CGFloat(0.16 + Double(index % 2) * 0.05),
                width: size.width * 0.38,
                height: size.height * 0.24
            )
            context.fill(Path(ellipseIn: rect), with: .color(shadow.opacity(0.72)))
        }
        var mountain = Path()
        mountain.move(to: CGPoint(x: 0, y: size.height * 0.74))
        mountain.addLine(to: CGPoint(x: size.width * 0.28, y: size.height * 0.46))
        mountain.addLine(to: CGPoint(x: size.width * 0.48, y: size.height * 0.68))
        mountain.addLine(to: CGPoint(x: size.width * 0.71, y: size.height * 0.40))
        mountain.addLine(to: CGPoint(x: size.width, y: size.height * 0.70))
        mountain.addLine(to: CGPoint(x: size.width, y: size.height))
        mountain.addLine(to: CGPoint(x: 0, y: size.height))
        mountain.closeSubpath()
        context.fill(mountain, with: .color(shadow))
        var bolt = Path()
        bolt.move(to: CGPoint(x: size.width * 0.62, y: size.height * 0.22))
        bolt.addLine(to: CGPoint(x: size.width * 0.51, y: size.height * 0.48))
        bolt.addLine(to: CGPoint(x: size.width * 0.59, y: size.height * 0.48))
        bolt.addLine(to: CGPoint(x: size.width * 0.47, y: size.height * 0.72))
        context.stroke(bolt, with: .color(Color(hex: 0xFFF1B8).opacity(0.92)), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
    }

    private func drawOceanScene(_ context: inout GraphicsContext, _ size: CGSize) {
        let sunRect = CGRect(x: size.width * 0.70, y: size.height * 0.13, width: size.height * 0.18, height: size.height * 0.18)
        context.fill(Path(ellipseIn: sunRect), with: .color(Color(hex: 0xFFE6A8).opacity(0.86)))
        context.fill(Path(CGRect(x: 0, y: size.height * 0.46, width: size.width, height: size.height * 0.54)), with: .color(Color(hex: 0x075C75).opacity(colorScheme == .dark ? 0.62 : 0.48)))
        for index in 0..<5 {
            let baseline = size.height * (0.49 + CGFloat(index) * 0.10)
            var wave = Path()
            wave.move(to: CGPoint(x: -12, y: baseline))
            for step in 0...16 {
                let x = CGFloat(step) / 16 * (size.width + 24) - 12
                let y = baseline + sin(CGFloat(step) * 0.95 + CGFloat(index)) * CGFloat(4 + index)
                wave.addLine(to: CGPoint(x: x, y: y))
            }
            context.stroke(wave, with: .color(ink.opacity(0.24 + Double(index) * 0.06)), style: StrokeStyle(lineWidth: 1.4 + CGFloat(index) * 0.35, lineCap: .round))
        }
    }

    private func drawWindScene(_ context: inout GraphicsContext, _ size: CGSize) {
        context.fill(Path(ellipseIn: CGRect(x: size.width * 0.72, y: size.height * 0.13, width: 34, height: 34)), with: .color(Color(hex: 0xFFF5CE).opacity(0.75)))
        var hill = Path()
        hill.move(to: CGPoint(x: 0, y: size.height * 0.65))
        hill.addCurve(to: CGPoint(x: size.width, y: size.height * 0.55), control1: CGPoint(x: size.width * 0.28, y: size.height * 0.45), control2: CGPoint(x: size.width * 0.64, y: size.height * 0.80))
        hill.addLine(to: CGPoint(x: size.width, y: size.height))
        hill.addLine(to: CGPoint(x: 0, y: size.height))
        hill.closeSubpath()
        context.fill(hill, with: .color(shadow))
        for index in 0..<18 {
            let x = size.width * CGFloat(index) / 18
            let base = size.height * CGFloat(0.66 + Double(index % 4) * 0.025)
            var grass = Path()
            grass.move(to: CGPoint(x: x, y: base + 24))
            grass.addQuadCurve(to: CGPoint(x: x + 14, y: base), control: CGPoint(x: x + 2, y: base + 7))
            context.stroke(grass, with: .color(ink.opacity(0.24)), lineWidth: 1.4)
        }
    }

    private func drawFanScene(_ context: inout GraphicsContext, _ size: CGSize) {
        context.fill(Path(CGRect(x: 0, y: size.height * 0.68, width: size.width, height: size.height * 0.32)), with: .color(shadow.opacity(0.45)))
        let center = CGPoint(x: size.width * 0.65, y: size.height * 0.43)
        let radius = min(size.width, size.height) * 0.24
        context.stroke(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)), with: .color(ink.opacity(0.72)), lineWidth: 4)
        for blade in 0..<5 {
            let angle = Double(blade) * .pi * 2 / 5
            var path = Path()
            path.move(to: center)
            path.addQuadCurve(
                to: CGPoint(x: center.x + cos(angle) * radius * 0.72, y: center.y + sin(angle) * radius * 0.72),
                control: CGPoint(x: center.x + cos(angle + 0.75) * radius * 0.62, y: center.y + sin(angle + 0.75) * radius * 0.62)
            )
            context.stroke(path, with: .color(ink.opacity(0.55)), style: StrokeStyle(lineWidth: radius * 0.14, lineCap: .round))
        }
        context.fill(Path(ellipseIn: CGRect(x: center.x - 6, y: center.y - 6, width: 12, height: 12)), with: .color(ink.opacity(0.9)))
        context.fill(Path(roundedRect: CGRect(x: center.x - 5, y: center.y + radius, width: 10, height: size.height * 0.23), cornerRadius: 4), with: .color(ink.opacity(0.62)))
    }

    private func drawTrainScene(_ context: inout GraphicsContext, _ size: CGSize) {
        let window = CGRect(x: size.width * 0.33, y: size.height * 0.11, width: size.width * 0.60, height: size.height * 0.61)
        context.fill(Path(roundedRect: window, cornerRadius: 22), with: .color(Color(hex: 0x182A42).opacity(0.86)))
        context.stroke(Path(roundedRect: window, cornerRadius: 22), with: .color(ink.opacity(0.48)), lineWidth: 5)
        for index in 0..<8 {
            let y = window.minY + 16 + CGFloat(index) * window.height / 8
            var streak = Path()
            streak.move(to: CGPoint(x: window.minX + CGFloat(index % 3) * 18, y: y))
            streak.addLine(to: CGPoint(x: window.maxX - 12, y: y - 3))
            context.stroke(streak, with: .color((index % 3 == 0 ? Color(hex: 0xFFB65C) : ink).opacity(0.34)), style: StrokeStyle(lineWidth: index % 3 == 0 ? 3 : 1.2, lineCap: .round))
        }
        var seat = Path()
        seat.move(to: CGPoint(x: 0, y: size.height * 0.35))
        seat.addQuadCurve(to: CGPoint(x: size.width * 0.42, y: size.height), control: CGPoint(x: size.width * 0.31, y: size.height * 0.48))
        seat.addLine(to: CGPoint(x: 0, y: size.height))
        seat.closeSubpath()
        context.fill(seat, with: .color(shadow.opacity(0.85)))
    }

    private func drawCabinScene(_ context: inout GraphicsContext, _ size: CGSize) {
        let window = CGRect(x: size.width * 0.48, y: size.height * 0.10, width: size.width * 0.38, height: size.height * 0.70)
        context.fill(Path(roundedRect: window, cornerRadius: window.width * 0.45), with: .color(Color(hex: 0x9FD4F4).opacity(0.82)))
        for index in 0..<4 {
            let cloud = CGRect(x: window.minX - 5 + CGFloat(index) * 22, y: window.midY + CGFloat(index % 2) * 12, width: 48, height: 16)
            context.fill(Path(ellipseIn: cloud), with: .color(.white.opacity(0.66)))
        }
        var wing = Path()
        wing.move(to: CGPoint(x: window.minX + 8, y: window.midY + 15))
        wing.addLine(to: CGPoint(x: window.maxX + 12, y: window.maxY - 8))
        wing.addLine(to: CGPoint(x: window.midX, y: window.midY + 22))
        wing.closeSubpath()
        context.fill(wing, with: .color(ink.opacity(0.62)))
        context.stroke(Path(roundedRect: window.insetBy(dx: -5, dy: -5), cornerRadius: window.width * 0.46), with: .color(ink.opacity(0.54)), lineWidth: 6)
        context.fill(Path(CGRect(x: 0, y: size.height * 0.76, width: size.width, height: size.height * 0.24)), with: .color(shadow.opacity(0.45)))
    }

    private func drawCampfireScene(_ context: inout GraphicsContext, _ size: CGSize) {
        context.fill(Path(CGRect(x: 0, y: size.height * 0.68, width: size.width, height: size.height * 0.32)), with: .color(shadow.opacity(0.56)))
        let center = CGPoint(x: size.width * 0.52, y: size.height * 0.67)
        context.fill(Path(ellipseIn: CGRect(x: center.x - 42, y: center.y - 9, width: 84, height: 20)), with: .color(Color(hex: 0xFF8B36).opacity(0.34)))
        for index in 0..<3 {
            var flame = Path()
            let x = center.x + CGFloat(index - 1) * 15
            flame.move(to: CGPoint(x: x - 12, y: center.y))
            flame.addQuadCurve(to: CGPoint(x: x, y: center.y - CGFloat(62 - index * 9)), control: CGPoint(x: x - 9, y: center.y - 38))
            flame.addQuadCurve(to: CGPoint(x: x + 12, y: center.y), control: CGPoint(x: x + 10, y: center.y - 30))
            flame.closeSubpath()
            context.fill(flame, with: .color(Color(hex: index == 1 ? 0xFFF1B0 : 0xFF7A2E).opacity(0.82)))
        }
    }

    private func drawAirConditionerScene(_ context: inout GraphicsContext, _ size: CGSize) {
        let unit = CGRect(x: size.width * 0.52, y: size.height * 0.14, width: size.width * 0.38, height: size.height * 0.17)
        context.fill(Path(roundedRect: unit, cornerRadius: 9), with: .color(ink.opacity(0.72)))
        context.fill(Path(roundedRect: unit.insetBy(dx: 7, dy: 9), cornerRadius: 5), with: .color(shadow.opacity(0.72)))
        for index in 0..<5 {
            let y = unit.maxY + 14 + CGFloat(index) * 18
            var air = Path()
            air.move(to: CGPoint(x: unit.midX - 8, y: y))
            air.addCurve(
                to: CGPoint(x: size.width * 0.18, y: y + 18),
                control1: CGPoint(x: size.width * 0.46, y: y + 2),
                control2: CGPoint(x: size.width * 0.34, y: y + 24)
            )
            context.stroke(air, with: .color(ink.opacity(0.13 + Double(index) * 0.025)), lineWidth: 1.4)
        }
    }

    private func drawCafeScene(_ context: inout GraphicsContext, _ size: CGSize) {
        context.fill(Path(CGRect(x: 0, y: size.height * 0.67, width: size.width, height: size.height * 0.33)), with: .color(shadow.opacity(0.42)))
        let cup = CGRect(x: size.width * 0.62, y: size.height * 0.54, width: size.width * 0.16, height: size.height * 0.14)
        context.fill(Path(roundedRect: cup, cornerRadius: 8), with: .color(ink.opacity(0.72)))
        context.stroke(Path(ellipseIn: CGRect(x: cup.maxX - 5, y: cup.minY + 8, width: cup.height * 0.66, height: cup.height * 0.60)), with: .color(ink.opacity(0.58)), lineWidth: 4)
        for index in 0..<3 {
            var steam = Path()
            let x = cup.minX + cup.width * (0.30 + CGFloat(index) * 0.20)
            steam.move(to: CGPoint(x: x, y: cup.minY - 2))
            steam.addCurve(
                to: CGPoint(x: x + CGFloat(index - 1) * 5, y: cup.minY - 42),
                control1: CGPoint(x: x - 9, y: cup.minY - 15),
                control2: CGPoint(x: x + 9, y: cup.minY - 27)
            )
            context.stroke(steam, with: .color(ink.opacity(0.25)), lineWidth: 1.5)
        }
    }

    private func drawLaundryScene(_ context: inout GraphicsContext, _ size: CGSize) {
        context.fill(Path(CGRect(x: 0, y: size.height * 0.72, width: size.width, height: size.height * 0.28)), with: .color(shadow.opacity(0.44)))
        for index in 0..<2 {
            let machine = CGRect(x: size.width * (0.44 + CGFloat(index) * 0.24), y: size.height * 0.24, width: size.width * 0.21, height: size.height * 0.49)
            context.fill(Path(roundedRect: machine, cornerRadius: 8), with: .color(ink.opacity(0.62)))
            let door = CGRect(x: machine.minX + machine.width * 0.14, y: machine.minY + machine.height * 0.30, width: machine.width * 0.72, height: machine.width * 0.72)
            context.fill(Path(ellipseIn: door), with: .color(shadow.opacity(0.78)))
            context.stroke(Path(ellipseIn: door.insetBy(dx: 4, dy: 4)), with: .color(ink.opacity(0.46)), lineWidth: 3)
        }
    }
}

private extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
