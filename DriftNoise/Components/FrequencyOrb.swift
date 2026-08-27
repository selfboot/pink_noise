import SwiftUI

struct FrequencyOrb: View {
    var isPlaying: Bool
    var size: CGFloat = 230

    @State private var animate = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.white.opacity(0.34),
                            DriftTheme.surface.opacity(0.96),
                            Color.black.opacity(0.12)
                        ],
                        center: .topLeading,
                        startRadius: 2,
                        endRadius: size * 0.72
                    )
                )

            blurredBlob(color: DriftTheme.pink, x: -0.22, y: -0.12, scale: 0.54, direction: 1)
            blurredBlob(color: DriftTheme.sage, x: 0.24, y: 0.18, scale: 0.52, direction: -1)
            blurredBlob(color: DriftTheme.amber, x: -0.08, y: 0.29, scale: 0.43, direction: 1)

            Canvas { context, canvasSize in
                for index in 0..<3 {
                    let inset = size * (0.19 + CGFloat(index) * 0.085)
                    let rect = CGRect(
                        x: inset,
                        y: inset * 1.05,
                        width: canvasSize.width - inset * 2,
                        height: canvasSize.height - inset * 2.1
                    )
                    context.stroke(
                        Path(ellipseIn: rect),
                        with: .color(.white.opacity(0.13 - Double(index) * 0.022)),
                        style: StrokeStyle(lineWidth: 1, dash: index == 1 ? [5, 7] : [])
                    )
                }
            }

            note(color: DriftTheme.pink, scale: 0.30, rotation: -12)
                .offset(x: -size * 0.20, y: animate ? -size * 0.14 : size * 0.02)
            note(color: DriftTheme.sage, scale: 0.36, rotation: 8)
                .offset(x: size * 0.09, y: animate ? size * 0.03 : -size * 0.13)
            note(color: DriftTheme.amber, scale: 0.23, rotation: 16)
                .offset(x: size * 0.25, y: animate ? -size * 0.20 : -size * 0.03)

            HStack(spacing: size * 0.026) {
                ForEach(0..<5, id: \.self) { index in
                    Capsule()
                        .fill(.white.opacity(0.54))
                        .frame(width: max(2, size * 0.012), height: size * barHeight(index))
                        .scaleEffect(y: animate ? 1 : 0.58, anchor: .bottom)
                }
            }
            .offset(y: size * 0.27)
        }
        .frame(width: size, height: size)
        .drawingGroup(opaque: false, colorMode: .linear)
        .clipShape(Circle())
        .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 1))
        .shadow(color: DriftTheme.pink.opacity(0.19), radius: size * 0.14, y: size * 0.04)
        .scaleEffect(isPlaying && animate ? 1.018 : 0.99)
        .onAppear { updateAnimation() }
        .onChange(of: isPlaying) { _, _ in updateAnimation() }
        .onChange(of: reduceMotion) { _, _ in updateAnimation() }
        .onChange(of: scenePhase) { _, _ in updateAnimation() }
        .accessibilityHidden(true)
    }

    private func note(color: Color, scale: CGFloat, rotation: Double) -> some View {
        Image(systemName: "music.note")
            .font(.system(size: size * scale, weight: .black, design: .rounded))
            .foregroundStyle(
                LinearGradient(
                    colors: [.white.opacity(0.94), color.opacity(0.94)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .shadow(color: color.opacity(0.52), radius: size * 0.035, y: size * 0.018)
            .rotationEffect(.degrees(rotation))
    }

    private func blurredBlob(
        color: Color,
        x: CGFloat,
        y: CGFloat,
        scale: CGFloat,
        direction: CGFloat
    ) -> some View {
        Circle()
            .fill(color.opacity(0.78))
            .frame(width: size * scale, height: size * scale)
            .blur(radius: size * 0.09)
            .offset(x: size * x * (animate ? direction : -direction), y: size * y)
    }

    private func barHeight(_ index: Int) -> CGFloat {
        [0.08, 0.14, 0.20, 0.13, 0.09][index]
    }

    private func updateAnimation() {
        guard isPlaying, scenePhase == .active, !reduceMotion else {
            animate = false
            return
        }
        withAnimation(.easeInOut(duration: 1.25).repeatForever(autoreverses: true)) {
            animate = true
        }
    }
}
