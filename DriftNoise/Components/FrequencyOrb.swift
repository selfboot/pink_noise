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

            orbitalRing(
                color: DriftTheme.pink,
                scale: 0.58,
                rotation: animate ? 18 : -8,
                lineWidth: max(2, size * 0.016)
            )
            orbitalRing(
                color: DriftTheme.sage,
                scale: 0.72,
                rotation: animate ? -32 : -6,
                lineWidth: max(1.5, size * 0.011)
            )
            orbitalRing(
                color: DriftTheme.amber,
                scale: 0.86,
                rotation: animate ? 52 : 24,
                lineWidth: max(1, size * 0.008)
            )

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

    private func orbitalRing(
        color: Color,
        scale: CGFloat,
        rotation: Double,
        lineWidth: CGFloat
    ) -> some View {
        Ellipse()
            .trim(from: 0.08, to: 0.78)
            .stroke(
                AngularGradient(
                    colors: [.white.opacity(0.72), color.opacity(0.82), .white.opacity(0.18)],
                    center: .center
                ),
                style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
            )
            .frame(width: size * scale, height: size * scale * 0.72)
            .rotationEffect(.degrees(rotation))
            .shadow(color: color.opacity(0.30), radius: size * 0.025)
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
        // A complete out-and-back cycle takes 24 seconds, so the visual reads
        // as breathing ambience instead of a music-player animation.
        withAnimation(.easeInOut(duration: 12).repeatForever(autoreverses: true)) {
            animate = true
        }
    }
}
