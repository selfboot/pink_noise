import SwiftUI

struct FrequencyOrb: View {
    var isPlaying: Bool
    var size: CGFloat = 230
    var kind: NoiseKind = .pink

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @State private var image: CGImage?

    var body: some View {
        let light = colorScheme == .light
        let artwork = OrbArtwork(kind: kind, light: light, diameter: size * displayScale)
        ZStack {
            halo(kind == .pink ? Color(red: 1, green: 0.34, blue: 0.59) : kind.color, y: -0.05)
            halo(kind == .pink ? Color(red: 0.49, green: 0.41, blue: 1) : kind.color, y: 0.07)

            if let image {
                let threads = Image(decorative: image, scale: displayScale)
                    .resizable()
                    .interpolation(.high)
                if isPlaying && scenePhase == .active && !reduceMotion {
                    threads.phaseAnimator([false, true]) { content, expanded in
                        content
                            .scaleEffect(expanded ? 1.05 : 1)
                            .rotationEffect(.degrees(expanded ? 15 : 0))
                    } animation: { _ in
                        .easeInOut(duration: 8)
                    }
                } else {
                    threads
                }
            }
        }
        .frame(width: size, height: size)
        .task(id: artwork) {
            let rendered = await OrbCache.shared.image(for: artwork)
            guard !Task.isCancelled else { return }
            image = rendered
        }
        .accessibilityHidden(true)
    }

    private func halo(_ color: Color, y: CGFloat) -> some View {
        Circle()
            .fill(RadialGradient(
                stops: [
                    .init(color: .clear, location: 0.23),
                    .init(color: color.opacity(0.12), location: 0.44),
                    .init(color: color.opacity(0.34), location: 0.60),
                    .init(color: color.opacity(0.08), location: 0.78),
                    .init(color: .clear, location: 1)
                ],
                center: .center, startRadius: 0, endRadius: size * 0.5
            ))
            .opacity(colorScheme == .light ? 0.48 : 0.76)
            .offset(x: size * y * 0.4, y: size * y)
    }
}

// Serialize cache misses off the main actor. Only the cached bitmap moves during playback.
private actor OrbCache {
    static let shared = OrbCache()
    private let images = NSCache<NSString, CGImage>()

    private init() {
        images.totalCostLimit = 20 * 1024 * 1024
    }

    func image(for artwork: OrbArtwork) -> CGImage? {
        let key = "\(artwork.kind.rawValue)-\(artwork.light)-\(artwork.pixels)" as NSString
        if let cached = images.object(forKey: key) { return cached }
        guard !Task.isCancelled, let image = artwork.render() else { return nil }
        images.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }
}

private struct OrbArtwork: Equatable, Sendable {
    let kind: NoiseKind
    let light: Bool
    let pixels: Int

    init(kind: NoiseKind, light: Bool, diameter: CGFloat) {
        self.kind = kind
        self.light = light
        // Bucket the texture size so live window resizing doesn't rebuild every point.
        pixels = [384, 768, 960].first { CGFloat($0) >= diameter } ?? 1152
    }

    private var palette: [Int] {
        switch kind {
        case .pink: [0xfd91bd, 0xffb597, 0xd497ff, 0x98acff, 0xa279ff, 0xfa87b3]
        case .white: [0xdaeafe, 0xe4efff, 0xb6d2ff, 0xced4f7, 0x81beec, 0xdadbf1]
        case .brown: [0xfa9258, 0xffbb8c, 0xffaf73, 0xb97e8c, 0xec8980, 0xffb072]
        case .green: [0x55f5b0, 0x9afacf, 0x73deb2, 0x72b8f7, 0x9affcc, 0x55f5b0]
        case .grey: [0xbec7db, 0xcad6ec, 0x9b9ec3, 0x89a1c8, 0xadb5cb, 0xdee3eb]
        case .blue: [0x6c88fb, 0x94ddff, 0x95b6ff, 0xb6a1ff, 0x788fff, 0x63b8ff]
        }
    }

    // Precompute the diagonal gradient once, avoiding a full-canvas clip for each thread.
    private func inks() -> [CGColor] {
        let stops = palette
        return (0...255).map { step in
            let position = CGFloat(step) * CGFloat(stops.count - 1) / 255
            let index = min(Int(position), stops.count - 2)
            func channel(_ shift: Int) -> CGFloat {
                let first = CGFloat(stops[index] >> shift & 255)
                let next = CGFloat(stops[index + 1] >> shift & 255)
                return (first + (next - first) * (position - CGFloat(index))) / 255
            }
            return CGColor(srgbRed: channel(16), green: channel(8), blue: channel(0), alpha: 1)
        }
    }

    // The same 380-unit coordinate space and filament contours as the A prototype.
    private func point(_ angle: CGFloat, _ phase: CGFloat) -> CGPoint {
        var radius = 118 + 14 * cos(3 * angle + phase * 4.8)
        radius += 11 * sin(2 * angle - phase * 4.9)
        radius += 19 * cos(2 * angle + 2.2 + phase * 5.2)
        radius += 8 * sin(4 * angle + phase * 2) + 6 * sin(angle + phase * 3.4)
        let direction = angle + 0.09 * sin(2 * angle + phase * 5)
        return CGPoint(x: cos(direction) * radius, y: sin(direction) * radius)
    }

    func render() -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                  bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        let scale = CGFloat(pixels) / 380
        context.translateBy(x: 0, y: CGFloat(pixels))
        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: 190, y: 184)
        context.setBlendMode(light ? .multiply : .plusLighter)

        let colors = inks()
        func ink(_ point: CGPoint) -> CGColor {
            let dot = (point.x + 95) * 185 + (point.y + 103) * 243
            let index = Int(dot * 255 / (185 * 185 + 243 * 243))
            return colors[max(0, min(255, index))]
        }

        var seed: UInt32 = 127
        func random() -> CGFloat {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return CGFloat(seed) / 4_294_967_296
        }

        let turn = CGFloat.pi * 2
        var segment = [CGPoint](repeating: .zero, count: 9)
        for i in 0..<166 {
            if Task.isCancelled { return nil }
            let phase = CGFloat(i) / 165
            let edge = i.isMultiple(of: 17)
            context.setLineWidth(edge ? 0.73 : 0.43)
            for j in 0...640 {
                let p = point(CGFloat(j) * turn / 640, phase)
                segment[j == 0 ? 0 : (j - 1) % 8 + 1] = p
                if random() < 0.32 {
                    let spread = pow(random(), 4) * 20 + 0.6
                    let size = 0.36 + pow(random(), 3) * 1.25
                    context.setAlpha((0.1 + pow(random(), 2) * 0.57) * (light ? 0.95 : 0.8))
                    let x = p.x + (random() - random()) * spread
                    let y = p.y + (random() - random()) * spread
                    context.setFillColor(ink(p))
                    context.fill(CGRect(x: x, y: y, width: size, height: size))
                }
                if j > 0 && j.isMultiple(of: 8) {
                    context.setAlpha((edge ? 0.42 : 0.16) * (light ? 0.93 : 1))
                    context.setStrokeColor(ink(segment[4]))
                    context.addLines(between: segment)
                    context.strokePath()
                    segment[0] = p
                }
            }
        }

        for _ in 0..<9000 {
            let angle = random() * turn
            let radius = 94 + random() * 85
            let size = 0.38 + pow(random(), 8) * 1.57
            let p = CGPoint(x: radius * cos(angle), y: radius * sin(angle))
            context.setAlpha(pow(random(), 3) * 0.8)
            context.setFillColor(ink(p))
            context.fill(CGRect(origin: p, size: CGSize(width: size, height: size)))
        }
        context.setAlpha(0.9)
        for _ in 0..<100 {
            let p = point(random() * turn, random())
            let radius = random() * 0.8 + 0.35
            context.setFillColor(ink(p))
            context.fillEllipse(in: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
        }
        return context.makeImage()
    }
}
