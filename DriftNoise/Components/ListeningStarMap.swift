import Combine
import MetalKit
import SwiftUI

/// Only this view consumes audio levels. The player and the rest of the page
/// continue to update at their usual cadence.
struct ListeningStarMap: View {
    let audio: AudioEngineController
    let kind: NoiseKind
    let enabled: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @State private var onScreen = false
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var pipeline: StarMapPipeline?
    @State private var unavailable = false

    var body: some View {
        ZStack {
            if let pipeline {
                StarMapSurface(
                    pipeline: pipeline,
                    audio: audio,
                    kind: kind,
                    light: colorScheme == .light,
                    running: enabled && onScreen && scenePhase == .active && !reduceMotion,
                    frameRate: lowPower ? 15 : 30
                )
            } else if unavailable {
                GeometryReader { geometry in
                    FrequencyOrb(isPlaying: false, size: geometry.size.width, kind: kind)
                }
            }
        }
        .onGeometryChange(for: Bool.self) { geometry in
            guard let viewport = geometry.bounds(of: .scrollView) else { return true }
            return viewport.intersects(CGRect(origin: .zero, size: geometry.size))
        } action: { onScreen = $0 }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
            .receive(on: DispatchQueue.main)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .task {
            pipeline = await StarMapPipeline.shared.value
            unavailable = pipeline == nil
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct StarMapSurface: UIViewRepresentable {
    let pipeline: StarMapPipeline
    let audio: AudioEngineController
    let kind: NoiseKind
    let light: Bool
    let running: Bool
    let frameRate: Int

    func makeCoordinator() -> Renderer {
        Renderer(pipeline: pipeline, audio: audio)
    }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: pipeline.queue.device)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        let renderer = context.coordinator
        let paletteChanged = renderer.frame.setPalette(kind, light: light)
        if view.preferredFramesPerSecond != frameRate {
            view.preferredFramesPerSecond = frameRate
        }
        if running != renderer.running {
            renderer.running = running
            view.enableSetNeedsDisplay = !running
            view.isPaused = !running
        }
        if !running && paletteChanged { view.setNeedsDisplay() }
    }

    static func dismantleUIView(_ view: MTKView, coordinator: Renderer) {
        view.isPaused = true
        view.delegate = nil
        coordinator.running = false
    }

    @MainActor final class Renderer: NSObject, MTKViewDelegate {
        let pipeline: StarMapPipeline
        let audio: AudioEngineController
        var frame = StarMapFrame()
        var running = false {
            didSet {
                guard running != oldValue else { return }
                audio.setVisualizationEnabled(running)
                lastDraw = CACurrentMediaTime()
            }
        }
        private var lastDraw: CFTimeInterval = 0

        init(pipeline: StarMapPipeline, audio: AudioEngineController) {
            self.pipeline = pipeline
            self.audio = audio
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            if view.isPaused { view.setNeedsDisplay() }
        }

        func draw(in view: MTKView) {
            guard view.drawableSize.width > 0, let pass = view.currentRenderPassDescriptor,
                  let drawable = view.currentDrawable, let command = pipeline.queue.makeCommandBuffer(),
                  let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return }
            if running {
                let now = CACurrentMediaTime()
                frame.advance(seconds: Float(min(now - lastDraw, 0.1)), levels: audio.visualizationLevels)
                lastDraw = now
            }
            frame.settings.x = Float(view.drawableSize.width) / 380
            encoder.setVertexBytes(&frame, length: MemoryLayout<StarMapFrame>.stride, index: 0)
            encoder.setVertexBuffer(pipeline.stars, offset: 0, index: 1)
            encoder.setRenderPipelineState(pipeline.links)
            encoder.setVertexBuffer(pipeline.indices, offset: 0, index: 2)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4,
                                   instanceCount: StarMapPipeline.edges.count / 2)
            encoder.setRenderPipelineState(pipeline.particles)
            encoder.drawPrimitives(type: .point, vertexStart: 0,
                                   vertexCount: StarMapPipeline.particleCount + StarMapPipeline.anchors.count)
            encoder.endEncoding()
            command.present(drawable)
            command.commit()
        }
    }
}

// Layout shared with StarMap.metal.txt. This is the only per-frame upload.
struct StarMapFrame {
    var bands = SIMD4<Float>.zero
    var settings = SIMD4<Float>(0, 0, Float(StarMapPipeline.particleCount), 0)
    var warm = SIMD4<Float>.zero
    var middle = SIMD4<Float>.zero
    var cool = SIMD4<Float>.zero

    mutating func advance(seconds: Float, levels: SIMD3<Float>) {
        let blend = 1 - exp(-seconds * 13)
        for band in 0..<3 {
            bands[band] += (levels[band] - bands[band]) * blend
        }
        // Advance by audible energy so even very steady noise can carry a wave.
        bands.w += seconds * min(1.3, (bands.x + bands.y + bands.z) * 1.25)
    }

    mutating func setPalette(_ kind: NoiseKind, light: Bool) -> Bool {
        let colors: (Int, Int, Int)
        switch kind {
        case .pink:  colors = (0xffbb86, 0xff659d, 0x7c9aff)
        case .brown: colors = (0xffd583, 0xff8444, 0xda67a6)
        case .white: colors = (0xfff6dd, 0xbedbff, 0x74bcff)
        case .grey:  colors = (0xd8e6ff, 0x9ca6dd, 0x7f92be)
        case .green: colors = (0xceff95, 0x42f8aa, 0x39b5ff)
        case .blue:  colors = (0x7ff5ff, 0x45acff, 0x9c71ff)
        }
        func rgb(_ value: Int) -> SIMD4<Float> {
            SIMD4(Float(value >> 16), Float(value >> 8 & 255), Float(value & 255), 255) / 255
        }
        let old = self
        settings.y = light ? 1 : 0
        warm = rgb(colors.0)
        middle = rgb(colors.1)
        cool = rgb(colors.2)
        return old.settings.y != settings.y || old.middle != middle
    }
}

struct StarMapPipeline {
    // Compile the bundled Metal source off the main thread once, even on
    // builds made without the optional offline Metal compiler.
    static let shared = Task.detached(priority: .userInitiated) { () -> StarMapPipeline? in
        do { return try StarMapPipeline() }
        catch {
            await DiagnosticLog.shared.record("star_map.pipeline_failed \(error.localizedDescription)")
            return nil
        }
    }

    let queue: MTLCommandQueue
    let particles: MTLRenderPipelineState
    let links: MTLRenderPipelineState
    let stars: MTLBuffer
    let indices: MTLBuffer

    private init?() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let source = Bundle.main.url(forResource: "StarMap.metal", withExtension: "txt"),
              let stars = device.makeBuffer(bytes: Self.anchors, length: Self.anchors.count * MemoryLayout<SIMD3<Float>>.stride),
              let indices = device.makeBuffer(bytes: Self.edges, length: Self.edges.count * MemoryLayout<UInt16>.stride)
        else { return nil }
        self.queue = queue
        self.stars = stars
        self.indices = indices
        let library = try device.makeLibrary(source: String(contentsOf: source, encoding: .utf8), options: nil)
        func pipeline(vertex: String, fragment: String) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = .bgra8Unorm
            color.isBlendingEnabled = true
            color.sourceRGBBlendFactor = .sourceAlpha
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        links = try pipeline(vertex: "linkVertex", fragment: "linkFragment")
        particles = try pipeline(vertex: "starVertex", fragment: "starFragment")
    }

    // Positions and magnitudes of the guide stars. Broken chains leave room
    // between the constellations for the moving bands of stardust.
    static let particleCount = 24_000
    static let anchors: [SIMD3<Float>] = [
        [-0.83, 0.14, 0.48], [-0.68, 0.27, 0.96], [-0.61, 0.54, 0.55], [-0.38, 0.51, 0.72],
        [-0.25, 0.77, 1.00], [-0.04, 0.85, 0.36], [-0.51, 0.20, 0.38], [-0.34, 0.32, 0.41],
        [0.03, 0.58, 0.56], [0.25, 0.68, 0.36], [0.43, 0.53, 0.95], [0.68, 0.56, 0.45],
        [0.63, 0.35, 0.74], [0.81, 0.17, 0.46], [0.38, 0.28, 0.46],
        [0.69, 0.03, 0.49], [0.76, -0.22, 1.00], [0.57, -0.35, 0.38], [0.48, -0.58, 0.82],
        [0.25, -0.47, 0.56], [0.09, -0.77, 0.94], [-0.12, -0.84, 0.49], [0.39, -0.72, 0.33],
        [-0.30, -0.64, 0.60], [-0.53, -0.66, 0.40], [-0.60, -0.43, 0.94],
        [-0.81, -0.31, 0.48], [-0.74, -0.10, 0.62], [-0.43, -0.19, 0.41], [-0.33, -0.38, 0.55],
        [-0.32, -0.03, 0.42], [-0.20, 0.06, 0.55], [-0.09, -0.10, 0.70], [0.04, 0.16, 1.00],
        [0.16, -0.03, 0.49], [0.31, 0.05, 0.60], [0.42, -0.08, 0.33]
    ]
    static let edges: [UInt16] = [
        0,1, 1,2, 2,3, 3,4, 4,5, 1,6, 6,7, 7,3, 1,3,
        8,9, 9,10, 10,11, 11,12, 10,12, 12,13, 10,14,
        15,16, 16,17, 17,18, 18,19, 19,20, 20,21, 18,22, 22,20, 17,19,
        23,24, 24,25, 25,26, 26,27, 25,28, 28,29, 29,23, 25,29,
        30,31, 31,32, 32,33, 33,34, 34,35, 35,36
    ]
}
