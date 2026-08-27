import SwiftUI

struct SoundsView: View {
    @Environment(AppModel.self) private var model
    @EnvironmentObject private var purchases: PurchaseManager
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var focusedSection: SoundLibrarySection

    init() {
        let arguments = ProcessInfo.processInfo.arguments
        let initialSection: SoundLibrarySection = arguments.contains("-driftSoundsPlaces")
            ? .places
            : arguments.contains("-driftSoundsNature") ? .nature : .all
        _focusedSection = State(initialValue: initialSection)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Sounds")
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                        Text("A small library, shaped for how you want to feel.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 18)
                    .padding(.bottom, 14)
                    .id(SoundLibrarySection.all)
                    .recordLibrarySectionPosition(.all)

                    Section {
                        soundLibrary
                    } header: {
                        SoundLibraryJumpBar(selection: focusedSection) { section in
                            focusedSection = section
                            withAnimation(.snappy(duration: 0.32)) {
                                proxy.scrollTo(section, anchor: scrollAnchor(for: section))
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 28)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .coordinateSpace(name: SoundLibraryCoordinate.name)
            .onPreferenceChange(SoundLibrarySectionPositionKey.self) { positions in
                let current = positions
                    .filter { $0.value <= 165 }
                    .max { $0.value < $1.value }?
                    .key ?? .all
                if focusedSection != current {
                    focusedSection = current
                }
            }
            .onAppear {
                let initialSection = focusedSection
                guard initialSection != .all else { return }
                DispatchQueue.main.async {
                    proxy.scrollTo(initialSection, anchor: scrollAnchor(for: initialSection))
                }
            }
        }
        .driftBackground()
        .accessibilityIdentifier("sounds.screen")
        .onDisappear { model.stopPreview() }
    }

    private func scrollAnchor(for section: SoundLibrarySection) -> UnitPoint {
        section == .all ? .top : UnitPoint(x: 0.5, y: 0.14)
    }

    private var soundLibrary: some View {
        VStack(alignment: .leading, spacing: 0) {
            SoundLibrarySectionHeader(
                title: "Noise colors",
                symbol: "waveform",
                count: NoiseKind.allCases.count,
                tint: DriftTheme.pink
            )
            .id(SoundLibrarySection.noise)
            .recordLibrarySectionPosition(.noise)
            .accessibilityIdentifier("sounds.section.noise")

            LazyVGrid(columns: noiseColumns, spacing: 9) {
                ForEach(NoiseKind.allCases) { kind in
                    CompactNoiseCard(
                        kind: kind,
                        selected: model.activeLibrarySource == .noise(kind),
                        isUnlocked: purchases.isPro,
                        isPreviewing: model.previewingSource == .noise(kind),
                        isPlaying: model.audio.isPlaying
                    ) {
                        if kind.isPro && !purchases.isPro {
                            model.previewLockedSource(.noise(kind))
                        } else if model.activeLibrarySource == .noise(kind) && model.audio.isPlaying {
                            model.audio.pause()
                        } else {
                            model.selectLibrarySource(.noise(kind), isPro: purchases.isPro)
                        }
                    }
                }
            }

            ambientSection(
                .nature,
                title: "Nature",
                symbol: "leaf.fill",
                tint: DriftTheme.sage,
                anchor: .nature
            )

            ambientSection(
                .places,
                title: "Places",
                symbol: "building.2.fill",
                tint: DriftTheme.amber,
                anchor: .places
            )
        }
    }

    private var noiseColumns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 2 : 3
        return Array(repeating: GridItem(.flexible(), spacing: 9), count: count)
    }

    @ViewBuilder
    private func ambientSection(
        _ group: AmbientGroup,
        title: LocalizedStringKey,
        symbol: String,
        tint: Color,
        anchor: SoundLibrarySection
    ) -> some View {
        let kinds = AmbientKind.libraryKinds(in: group)
        SoundLibrarySectionHeader(
            title: title,
            symbol: symbol,
            count: kinds.count,
            tint: tint
        )
        .id(anchor)
        .recordLibrarySectionPosition(anchor)
        .accessibilityIdentifier("sounds.section.\(anchor.rawValue)")

        VStack(spacing: 10) {
            ForEach(kinds) { kind in
                AmbientSoundCard(
                    kind: kind,
                    selected: model.activeLibrarySource == .ambient(kind),
                    previewing: model.previewingSource == .ambient(kind),
                    isPlaying: model.audio.isPlaying,
                    isUnlocked: purchases.isPro
                ) {
                    if kind.isPro && !purchases.isPro {
                        model.previewLockedSource(.ambient(kind))
                    } else if model.activeLibrarySource == .ambient(kind) && model.audio.isPlaying {
                        model.audio.pause()
                    } else {
                        model.selectLibrarySource(.ambient(kind), isPro: purchases.isPro)
                    }
                }
            }
        }
    }
}

private enum SoundLibrarySection: String, Hashable {
    case all
    case noise
    case nature
    case places
}

private enum SoundLibraryCoordinate {
    static let name = "sounds.library.coordinate"
}

private struct SoundLibrarySectionPositionKey: PreferenceKey {
    static var defaultValue: [SoundLibrarySection: CGFloat] = [:]

    static func reduce(
        value: inout [SoundLibrarySection: CGFloat],
        nextValue: () -> [SoundLibrarySection: CGFloat]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

private extension View {
    func recordLibrarySectionPosition(_ section: SoundLibrarySection) -> some View {
        background {
            GeometryReader { geometry in
                Color.clear.preference(
                    key: SoundLibrarySectionPositionKey.self,
                    value: [
                        section: geometry.frame(in: .named(SoundLibraryCoordinate.name)).minY
                    ]
                )
            }
        }
    }
}

private struct SoundLibraryJumpBar: View {
    let selection: SoundLibrarySection
    let action: (SoundLibrarySection) -> Void

    var body: some View {
        HStack(spacing: 7) {
            jumpButton("All", section: .all)
            jumpButton("Noise colors", section: .noise)
            jumpButton("Nature", section: .nature)
            jumpButton("Places", section: .places)
        }
        .padding(.vertical, 10)
        .background(DriftTheme.background.opacity(0.96))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(DriftTheme.hairline)
                .frame(height: 1)
        }
    }

    private func jumpButton(
        _ title: LocalizedStringKey,
        section: SoundLibrarySection
    ) -> some View {
        Button {
            action(section)
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 34)
                .foregroundStyle(selection == section ? Color.black : Color.primary.opacity(0.78))
                .background(
                    selection == section ? DriftTheme.pink : DriftTheme.surface,
                    in: Capsule()
                )
                .overlay {
                    Capsule()
                        .stroke(selection == section ? Color.clear : DriftTheme.hairline, lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("sounds.jump.\(section.rawValue)")
        .accessibilityAddTraits(selection == section ? .isSelected : [])
    }
}

private struct SoundLibrarySectionHeader: View {
    let title: LocalizedStringKey
    let symbol: String
    let count: Int
    let tint: Color

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            Text(title)
                .font(.title3.weight(.bold))

            Spacer()

            Text("\(count)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(DriftTheme.secondarySurface, in: Capsule())
        }
        .padding(.top, 22)
        .padding(.bottom, 10)
    }
}

private struct CompactNoiseCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let kind: NoiseKind
    let selected: Bool
    let isUnlocked: Bool
    let isPreviewing: Bool
    let isPlaying: Bool
    let action: () -> Void

    private var isActive: Bool { selected || isPreviewing }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: kind.symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(kind.color)
                        .frame(width: 34, height: 34)
                        .background(kind.color.opacity(0.16), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                    Spacer(minLength: 0)

                    if kind.isPro && !isUnlocked {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(DriftTheme.violet)
                            .frame(width: 22, height: 22)
                            .background(DriftTheme.violet.opacity(0.12), in: Circle())
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.displayName)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)
                    Text(kind.subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                        .minimumScaleFactor(0.8)
                }

                Spacer(minLength: 0)

                HStack(spacing: 5) {
                    Capsule()
                        .fill(kind.color)
                        .frame(width: isActive ? 22 : 10, height: 4)
                    Text(statusText)
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(isActive ? kind.color : .secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                    Spacer(minLength: 0)
                    Image(systemName: actionSymbol)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(isActive ? Color.white : kind.color)
                        .frame(width: 25, height: 25)
                        .background(isActive ? kind.color : kind.color.opacity(0.14), in: Circle())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: dynamicTypeSize.isAccessibilitySize ? 132 : 108, alignment: .top)
            .padding(11)
            .background {
                LinearGradient(
                    colors: [kind.color.opacity(0.16), DriftTheme.surface, DriftTheme.surface],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(isActive ? kind.color : DriftTheme.hairline, lineWidth: isActive ? 2 : 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("sound.noise.\(kind.rawValue)")
        .accessibilityLabel("\(kind.displayName), \(kind.subtitle)\(kind.isPro && !isUnlocked ? ", Pro" : "")")
        .accessibilityHint(kind.isPro && !isUnlocked ? "Plays a 30-second preview" : "Selects this sound")
        .accessibilityValue(accessibilityValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var actionSymbol: String {
        if isPreviewing { return "stop.fill" }
        if selected && isPlaying { return "pause.fill" }
        if selected { return "checkmark" }
        return "play.fill"
    }

    private var statusText: LocalizedStringKey {
        if isPreviewing { return "Previewing" }
        if selected && isPlaying { return "Playing" }
        if selected { return "Selected" }
        return "Listen"
    }

    private var accessibilityValue: String {
        if isPreviewing { return AppLocalization.string("Previewing") }
        if selected && isPlaying { return AppLocalization.string("Playing") }
        if selected { return AppLocalization.string("Selected") }
        return AppLocalization.string("Not selected")
    }
}

private struct AmbientSoundCard: View {
    let kind: AmbientKind
    let selected: Bool
    let previewing: Bool
    let isPlaying: Bool
    let isUnlocked: Bool
    let action: () -> Void

    private var isActive: Bool { previewing || selected }

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .bottomLeading) {
                AmbientSceneBackdrop(kind: kind, isActive: isActive && isPlaying)

                LinearGradient(
                    colors: [.clear, .black.opacity(0.18), .black.opacity(0.72)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Image(systemName: kind.symbol)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Spacer()
                        if kind.isPro && !isUnlocked {
                            Label("PRO", systemImage: "lock.fill")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                    }

                    Spacer(minLength: 12)

                    HStack(alignment: .bottom, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(kind.name)
                                .font(.headline)
                            Text(kind.subtitle)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.78))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        HStack(spacing: 7) {
                            if isActive {
                                Text(statusText)
                                    .font(.system(size: 9, weight: .bold))
                                    .textCase(.uppercase)
                            }
                            Image(systemName: actionSymbol)
                                .font(.system(size: 12, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, isActive ? 11 : 0)
                        .frame(minWidth: 36, minHeight: 36)
                        .background(isActive ? kind.accentColor.opacity(0.9) : .white.opacity(0.16), in: Capsule())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 18)
            }
            .frame(height: 158)
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(isActive ? kind.accentColor : .white.opacity(0.12), lineWidth: isActive ? 2 : 1)
            }
            .shadow(color: kind.accentColor.opacity(isActive ? 0.22 : 0.08), radius: 16, y: 8)
        }
        .buttonStyle(.plain)
        .frame(height: 158)
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityIdentifier("sound.ambient.\(kind.rawValue)")
        .accessibilityLabel("\(kind.name), \(kind.subtitle)")
        .accessibilityHint(
            kind.isPro && !isUnlocked
                ? AppLocalization.string("Plays a 30-second preview")
                : AppLocalization.string("Selects this sound")
        )
        .accessibilityValue(accessibilityValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var actionSymbol: String {
        if previewing { return "stop.fill" }
        if selected && isPlaying { return "pause.fill" }
        if selected { return "checkmark" }
        return "play.fill"
    }

    private var statusText: LocalizedStringKey {
        previewing ? "Previewing" : (selected && isPlaying ? "Playing" : "Selected")
    }

    private var accessibilityValue: String {
        if previewing { return AppLocalization.string("Previewing") }
        if selected && isPlaying { return AppLocalization.string("Playing") }
        if selected { return AppLocalization.string("Selected") }
        return AppLocalization.string("Not selected")
    }
}

private struct AmbientSceneBackdrop: View {
    let kind: AmbientKind
    let isActive: Bool

    var body: some View {
        ZStack {
            AmbientSceneArtwork(kind: kind)
            AmbientMotionLayer(kind: kind, isActive: isActive)
                .opacity(isActive ? 0.48 : 0.12)
            LinearGradient(
                colors: [.black.opacity(0.02), .clear, .black.opacity(0.30)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .accessibilityHidden(true)
    }
}

struct AmbientPlaybackEffect: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let kind: AmbientKind?
    let isPlaying: Bool

    var body: some View {
        Group {
            if let kind, isPlaying {
                GeometryReader { geometry in
                    ZStack {
                        AmbientSceneArtwork(kind: kind)
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .clipped()
                            .blur(radius: 34)
                            .scaleEffect(1.16)
                            .opacity(0.14)
                            .blendMode(.softLight)

                        LinearGradient(
                            colors: [
                                kind.accentColor.opacity(0.13),
                                .clear,
                                kind.sceneColors.last?.opacity(0.09) ?? .clear
                            ],
                            startPoint: .topTrailing,
                            endPoint: .bottomLeading
                        )

                        AmbientMotionLayer(kind: kind, isActive: !reduceMotion)
                            .opacity(effectOpacity(for: kind))
                            .blendMode(.plusLighter)
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                }
                .ignoresSafeArea()
                .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .animation(.easeInOut(duration: 0.6), value: kind)
        .animation(.easeInOut(duration: 0.35), value: isPlaying)
    }

    private func effectOpacity(for kind: AmbientKind) -> Double {
        switch kind {
        case .thunder: 0.58
        case .rain: 0.34
        case .campfire: 0.38
        case .summerNight, .forestMorning: 0.34
        case .ocean, .wind, .forestStream: 0.30
        case .fan, .train, .cabin, .airConditioner, .quietCafe, .warmLaundry: 0.26
        }
    }
}

private struct AmbientMotionLayer: View {
    let kind: AmbientKind
    let isActive: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !isActive)) { timeline in
            Canvas { context, size in
                let time = timeline.date.timeIntervalSinceReferenceDate
                switch kind {
                case .rain:
                    drawRain(in: &context, size: size, time: time)
                case .thunder:
                    drawThunder(in: &context, size: size, time: time)
                case .ocean:
                    drawOcean(in: &context, size: size, time: time)
                case .wind:
                    drawWind(in: &context, size: size, time: time)
                case .summerNight:
                    drawFireflies(in: &context, size: size, time: time)
                case .forestStream:
                    drawStream(in: &context, size: size, time: time)
                case .campfire:
                    drawEmbers(in: &context, size: size, time: time)
                case .forestMorning:
                    drawDawnMotes(in: &context, size: size, time: time)
                case .fan:
                    drawFan(in: &context, size: size, time: time)
                case .train:
                    drawTrain(in: &context, size: size, time: time)
                case .cabin:
                    drawCabin(in: &context, size: size, time: time)
                case .airConditioner:
                    drawAirFlow(in: &context, size: size, time: time)
                case .quietCafe:
                    drawCafeSteam(in: &context, size: size, time: time)
                case .warmLaundry:
                    drawLaundry(in: &context, size: size, time: time)
                }
            }
        }
    }

    private func drawRain(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        for index in 0..<38 {
            let speed = 118.0 + Double(index % 7) * 13
            let x = CGFloat((index * 47 + 19) % 103) / 102 * size.width
            let y = CGFloat((time * speed + Double(index * 61)).truncatingRemainder(dividingBy: Double(size.height + 90))) - 45
            let length = CGFloat(15 + index % 5 * 7)
            var path = Path()
            path.move(to: CGPoint(x: x + length * 0.12, y: y - length))
            path.addLine(to: CGPoint(x: x, y: y))
            context.stroke(path, with: .color(.white.opacity(0.20 + Double(index % 4) * 0.045)), lineWidth: index % 5 == 0 ? 1.6 : 0.9)
        }
    }

    private func drawThunder(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let cycle = time.truncatingRemainder(dividingBy: 7.8)
        let flash = cycle < 0.08 ? 0.50 : (cycle > 0.16 && cycle < 0.23 ? 0.22 : 0)
        if flash > 0 {
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white.opacity(flash)))
        }

        if cycle < 0.36 {
            var bolt = Path()
            bolt.move(to: CGPoint(x: size.width * 0.70, y: -8))
            bolt.addLine(to: CGPoint(x: size.width * 0.64, y: size.height * 0.20))
            bolt.addLine(to: CGPoint(x: size.width * 0.68, y: size.height * 0.31))
            bolt.addLine(to: CGPoint(x: size.width * 0.58, y: size.height * 0.53))
            bolt.addLine(to: CGPoint(x: size.width * 0.62, y: size.height * 0.66))
            context.stroke(bolt, with: .color(.white.opacity(0.82)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))

            var branch = Path()
            branch.move(to: CGPoint(x: size.width * 0.64, y: size.height * 0.21))
            branch.addLine(to: CGPoint(x: size.width * 0.54, y: size.height * 0.30))
            branch.addLine(to: CGPoint(x: size.width * 0.50, y: size.height * 0.42))
            context.stroke(branch, with: .color(.white.opacity(0.56)), lineWidth: 1.3)
        }
    }

    private func drawOcean(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        for index in 0..<5 {
            let baseline = size.height * (0.28 + CGFloat(index) * 0.14)
            let amplitude = CGFloat(8 + index * 3)
            var path = Path()
            path.move(to: CGPoint(x: -20, y: baseline))
            for step in 0...32 {
                let x = CGFloat(step) / 32 * (size.width + 40) - 20
                let phase = Double(step) * 0.52 + time * (0.42 + Double(index) * 0.06) + Double(index)
                path.addLine(to: CGPoint(x: x, y: baseline + CGFloat(sin(phase)) * amplitude))
            }
            context.stroke(path, with: .color(.white.opacity(0.13 + Double(index) * 0.045)), style: StrokeStyle(lineWidth: CGFloat(1.4 + Double(index) * 0.45), lineCap: .round))
        }
    }

    private func drawWind(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        for index in 0..<12 {
            let speed = 28.0 + Double(index % 5) * 9
            let travel = (time * speed + Double(index * 89)).truncatingRemainder(dividingBy: Double(size.width + 220))
            let x = CGFloat(travel) - 110
            let y = size.height * CGFloat(0.10 + Double((index * 19) % 83) / 100)
            let length = CGFloat(48 + index % 4 * 28)
            var path = Path()
            path.move(to: CGPoint(x: x, y: y))
            path.addCurve(
                to: CGPoint(x: x + length, y: y + CGFloat(index % 3 - 1) * 8),
                control1: CGPoint(x: x + length * 0.32, y: y - 13),
                control2: CGPoint(x: x + length * 0.72, y: y + 13)
            )
            context.stroke(path, with: .color(.white.opacity(0.10 + Double(index % 4) * 0.035)), style: StrokeStyle(lineWidth: index % 4 == 0 ? 2.0 : 1.1, lineCap: .round))
        }
    }

    private func drawFireflies(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        for index in 0..<20 {
            let phase = time * (0.34 + Double(index % 4) * 0.08) + Double(index) * 1.73
            let x = size.width * CGFloat(0.04 + Double((index * 37) % 91) / 100)
                + CGFloat(sin(phase)) * 18
            let y = size.height * CGFloat(0.22 + Double((index * 29) % 65) / 100)
                + CGFloat(cos(phase * 0.73)) * 13
            let glow = 0.10 + max(0, sin(phase * 1.8)) * 0.34
            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 3.2, height: 3.2)), with: .color(Color.yellow.opacity(glow)))
        }
    }

    private func drawStream(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        for index in 0..<7 {
            let baseline = size.height * (0.26 + CGFloat(index) * 0.105)
            var path = Path()
            path.move(to: CGPoint(x: -20, y: baseline))
            for step in 0...36 {
                let x = CGFloat(step) / 36 * (size.width + 40) - 20
                let phase = Double(step) * 0.63 + time * (0.72 + Double(index) * 0.05)
                path.addLine(to: CGPoint(x: x, y: baseline + CGFloat(sin(phase)) * CGFloat(2.5 + Double(index) * 0.5)))
            }
            context.stroke(path, with: .color(.white.opacity(0.09 + Double(index) * 0.025)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
        }
    }

    private func drawEmbers(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        for index in 0..<24 {
            let speed = 18.0 + Double(index % 6) * 4.5
            let travel = (time * speed + Double(index * 31)).truncatingRemainder(dividingBy: Double(size.height * 0.68))
            let x = size.width * CGFloat(0.36 + Double((index * 17) % 31) / 100)
                + CGFloat(sin(time + Double(index))) * 14
            let y = size.height * 0.86 - CGFloat(travel)
            let opacity = max(0.04, 0.34 - travel / Double(max(size.height, 1)) * 0.35)
            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2.4, height: 2.4)), with: .color(kind.accentColor.opacity(opacity)))
        }
    }

    private func drawDawnMotes(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        for index in 0..<18 {
            let travel = (time * (5.0 + Double(index % 4)) + Double(index * 47)).truncatingRemainder(dividingBy: Double(size.width + 80))
            let x = CGFloat(travel) - 40
            let y = size.height * CGFloat(0.16 + Double((index * 23) % 68) / 100)
                + CGFloat(sin(time * 0.45 + Double(index))) * 8
            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2.2, height: 2.2)), with: .color(Color.white.opacity(0.08 + Double(index % 3) * 0.035)))
        }
    }

    private func drawFan(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let center = CGPoint(x: size.width * 0.68, y: size.height * 0.44)
        let radius = min(size.width, size.height) * 0.22
        context.stroke(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)), with: .color(.white.opacity(0.14)), lineWidth: 2)
        for blade in 0..<5 {
            let angle = time * 1.35 + Double(blade) * (.pi * 2 / 5)
            let end = CGPoint(
                x: center.x + CGFloat(cos(angle)) * radius * 0.78,
                y: center.y + CGFloat(sin(angle)) * radius * 0.78
            )
            var path = Path()
            path.move(to: center)
            path.addQuadCurve(
                to: end,
                control: CGPoint(
                    x: center.x + CGFloat(cos(angle + 0.72)) * radius * 0.62,
                    y: center.y + CGFloat(sin(angle + 0.72)) * radius * 0.62
                )
            )
            context.stroke(path, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: radius * 0.13, lineCap: .round))
        }
    }

    private func drawTrain(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        for index in 0..<18 {
            let speed = 120.0 + Double(index % 5) * 34
            let travel = (time * speed + Double(index * 127)).truncatingRemainder(dividingBy: Double(size.width + 300))
            let x = size.width + 140 - CGFloat(travel)
            let y = size.height * CGFloat(0.08 + Double((index * 31) % 86) / 100)
            let length = CGFloat(30 + index % 6 * 28)
            var path = Path()
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x - length, y: y))
            context.stroke(path, with: .color((index % 4 == 0 ? kind.accentColor : .white).opacity(0.10 + Double(index % 4) * 0.04)), style: StrokeStyle(lineWidth: index % 5 == 0 ? 2.5 : 1.1, lineCap: .round))
        }
    }

    private func drawCabin(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        for index in 0..<10 {
            let travel = (time * (10 + Double(index % 3) * 3) + Double(index * 131)).truncatingRemainder(dividingBy: Double(size.width + 260))
            let x = CGFloat(travel) - 130
            let y = size.height * CGFloat(0.12 + Double((index * 23) % 72) / 100)
            let width = CGFloat(80 + index % 4 * 34)
            let rect = CGRect(x: x, y: y, width: width, height: width * 0.24)
            context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.055 + Double(index % 3) * 0.025)))
        }
    }

    private func drawAirFlow(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        for index in 0..<14 {
            let speed = 22.0 + Double(index % 4) * 6
            let travel = (time * speed + Double(index * 73)).truncatingRemainder(dividingBy: Double(size.width + 220))
            let x = size.width + 90 - CGFloat(travel)
            let y = size.height * CGFloat(0.08 + Double((index * 17) % 72) / 100)
            var path = Path()
            path.move(to: CGPoint(x: x, y: y))
            path.addCurve(
                to: CGPoint(x: x - 94, y: y + CGFloat(index % 3 - 1) * 12),
                control1: CGPoint(x: x - 28, y: y - 10),
                control2: CGPoint(x: x - 66, y: y + 10)
            )
            context.stroke(path, with: .color(.white.opacity(0.07 + Double(index % 4) * 0.025)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
        }
    }

    private func drawCafeSteam(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        for index in 0..<16 {
            let rise = (time * (8 + Double(index % 4) * 2) + Double(index * 41)).truncatingRemainder(dividingBy: Double(size.height * 0.74))
            let x = size.width * CGFloat(0.12 + Double((index * 37) % 78) / 100)
                + CGFloat(sin(time * 0.42 + Double(index))) * 9
            let y = size.height * 0.88 - CGFloat(rise)
            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2.6, height: 2.6)), with: .color(kind.accentColor.opacity(0.08 + Double(index % 3) * 0.035)))
        }
    }

    private func drawLaundry(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        for index in 0..<2 {
            let center = CGPoint(x: size.width * (0.54 + CGFloat(index) * 0.24), y: size.height * 0.56)
            let radius = min(size.width, size.height) * 0.13
            let start = Angle(radians: time * (0.48 + Double(index) * 0.07))
            var arc = Path()
            arc.addArc(
                center: center,
                radius: radius,
                startAngle: start,
                endAngle: start + .degrees(250),
                clockwise: false
            )
            context.stroke(arc, with: .color(.white.opacity(0.13)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            context.stroke(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)), with: .color(.white.opacity(0.06)), lineWidth: 1)
        }
    }
}
