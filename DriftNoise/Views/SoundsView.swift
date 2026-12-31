import SwiftUI

struct SoundsView: View {
    @Environment(AppModel.self) private var model
    @EnvironmentObject private var purchases: PurchaseManager
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
            VStack(spacing: 0) {
                if !scrollsHeader { header }

                SoundLibraryJumpBar(selection: focusedSection) { section in
                    focusedSection = section
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.32)) {
                        proxy.scrollTo(section, anchor: .top)
                    }
                }

                GeometryReader { viewport in
                    ScrollView {
                        soundLibrary(in: viewport.size)
                    }
                    .scrollIndicators(.hidden)
                    .coordinateSpace(name: SoundLibraryCoordinate.name)
                    .onPreferenceChange(SoundLibrarySectionPositionKey.self) { positions in
                        let isAtTop = (positions[.all] ?? -.infinity) >= -1
                        let current: SoundLibrarySection = isAtTop ? .all : positions
                            .filter { $0.value <= 40 }
                            .max { $0.value < $1.value }?
                            .key ?? .all
                        if focusedSection != current { focusedSection = current }
                    }
                    .accessibilityIdentifier("sounds.screen")
                }
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
            .onAppear {
                let initialSection = focusedSection
                guard initialSection != .all else { return }
                DispatchQueue.main.async {
                    proxy.scrollTo(initialSection, anchor: .top)
                }
            }
        }
        .driftBackground()
        .onDisappear { model.stopPreview() }
    }

    private var scrollsHeader: Bool {
        dynamicTypeSize.isAccessibilitySize || verticalSizeClass == .compact
    }

    private var header: some View {
        HStack(spacing: 6) {
            Button {
                model.selectedTab = .listen
            } label: {
                Image(systemName: "chevron.backward")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Back")
            .accessibilityIdentifier("sounds.back")

            Text("Sound library")
                .font(.system(.title3, design: .rounded, weight: .bold))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)

            Button {
                model.stopPreview()
                model.showStudio = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Studio")
            .accessibilityIdentifier("sounds.studio")
        }
        .buttonStyle(.plain)
        .font(.system(size: 19, weight: .medium))
        .padding(.horizontal, -10)
    }

    private func state(for source: SoundSource) -> LibraryCardState {
        if model.previewingSource == source { return .previewing }
        if source.isPro && !purchases.isPro { return .locked }
        guard model.activeLibrarySource == source else { return .idle }
        return model.audio.isPlaying ? .playing : .selected
    }

    private func activate(_ source: SoundSource) {
        switch state(for: source) {
        case .playing, .selected, .previewing:
            // Re-selecting would discard the saved name and Studio adjustments.
            model.togglePlayback()
        case .locked:
            model.previewLockedSource(source)
        case .idle:
            // A preview hides the previous selection. Restore it before deciding
            // whether this tap should load another source or resume the same mix.
            if model.previewingSource != nil {
                model.stopPreview()
                if model.activeLibrarySource == source {
                    if !model.audio.isPlaying { model.togglePlayback() }
                    return
                }
            }
            model.selectLibrarySource(source, isPro: purchases.isPro)
        }
    }

    private func soundLibrary(in viewport: CGSize) -> some View {
        let wideLayout = viewport.width >= 520 && dynamicTypeSize < .xxLarge
        let singleColumn = dynamicTypeSize.isAccessibilitySize || viewport.width < 290
            || (viewport.width < 340 && dynamicTypeSize >= .xxLarge)
        let count = singleColumn ? 1 : (wideLayout ? 3 : 2)
        let compact = viewport.height < 550
        let gap: CGFloat = compact ? 10 : 12
        let columns = Array(repeating: GridItem(.flexible(), spacing: gap, alignment: .top), count: count)
        return VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .frame(height: 8)
                .id(SoundLibrarySection.all)
                .recordLibrarySectionPosition(.all)
                .accessibilityHidden(true)

            if scrollsHeader { header.padding(.bottom, 8) }

            sectionTitle("Noise colors", section: .noise, count: NoiseKind.allCases.count)
            LazyVGrid(columns: columns, spacing: gap) {
                ForEach(NoiseKind.allCases) { kind in
                    let source = SoundSource.noise(kind)
                    SoundLibraryTile(
                        source: source, subtitle: kind.subtitle, state: state(for: source),
                        compact: compact, action: { activate(source) }
                    )
                }
            }

            ForEach(AmbientGroup.allCases) { group in
                let kinds = AmbientKind.libraryKinds(in: group)
                let isNature = group == .nature
                VStack(alignment: .leading, spacing: 0) {
                    sectionTitle(isNature ? "Nature" : "Places", section: isNature ? .nature : .places, count: kinds.count)
                    LazyVGrid(columns: columns, spacing: gap) {
                        ForEach(kinds) { kind in
                            let source = SoundSource.ambient(kind)
                            SoundLibraryTile(
                                source: source, subtitle: kind.subtitle, state: state(for: source),
                                compact: compact, action: { activate(source) }
                            )
                        }
                    }
                }
                // Leave enough scroll range to align the last jump even on iPad.
                .frame(minHeight: isNature ? nil : viewport.height, alignment: .top)
                .padding(.top, compact ? 8 : 12)
            }
        }
    }

    private func sectionTitle(_ title: LocalizedStringKey, section: SoundLibrarySection, count: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.title3.weight(.semibold))
            Text(count, format: .number)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(DriftTheme.subtle)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("sounds.section.\(section.rawValue)")
        .padding(.bottom, 11)
        .padding(.top, section == .noise ? 0 : 8)
        .id(section)
        .recordLibrarySectionPosition(section)
    }
}

enum SoundLibrarySection: String, Hashable {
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

struct SoundLibraryJumpBar: View {
    let selection: SoundLibrarySection
    var identifierPrefix = "sounds"
    let action: (SoundLibrarySection) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            categories
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    categories
                }
                .scrollIndicators(.hidden)
                .onAppear { proxy.scrollTo(selection.rawValue, anchor: .center) }
                .onChange(of: selection) { _, section in
                    proxy.scrollTo(section.rawValue, anchor: .center)
                }
            }
        }
    }

    private var categories: some View {
        HStack(spacing: 10) {
            jumpButton("All", section: .all)
            jumpButton("Noise colors", section: .noise)
            jumpButton("Nature", section: .nature)
            jumpButton("Places", section: .places)
        }
    }

    private func jumpButton(
        _ title: LocalizedStringKey,
        section: SoundLibrarySection
    ) -> some View {
        let selected = selection == section
        return Button {
            action(section)
        } label: {
            Text(title)
                .font(.subheadline.weight(selected ? .semibold : .medium))
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: 44, minHeight: 44)
                .frame(maxWidth: .infinity)
                .foregroundStyle(selected ? DriftTheme.accent : DriftTheme.subtle)
                .overlay(alignment: .bottom) {
                    if selected {
                        Capsule().fill(DriftTheme.accent)
                            .frame(width: 22, height: 3)
                            .padding(.bottom, 2)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(section.rawValue)
        .accessibilityIdentifier("\(identifierPrefix).jump.\(section.rawValue)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private enum LibraryCardState {
    case idle, locked, selected, playing, previewing

    var isSelected: Bool { self == .selected || self == .playing }
    var isActive: Bool { isSelected || self == .previewing }
    var isLocked: Bool { self == .locked || self == .previewing }

    var symbol: String {
        switch self {
        case .selected: "checkmark"
        case .playing: "pause.fill"
        case .previewing: "stop.fill"
        default: "play.fill"
        }
    }

    var title: String {
        switch self {
        case .idle: AppLocalization.string("Listen")
        case .locked: AppLocalization.string("30s")
        case .selected: AppLocalization.string("Selected")
        case .playing: AppLocalization.string("Playing")
        case .previewing: AppLocalization.string("Previewing")
        }
    }

    var hint: String {
        switch self {
        case .locked: AppLocalization.string("Plays a 30-second preview")
        case .previewing: AppLocalization.string("Stop preview")
        case .playing: AppLocalization.string("Pause")
        case .idle, .selected: AppLocalization.string("Play")
        }
    }
}

private extension View {
    func soundCardAccessibility(name: String, subtitle: String, state: LibraryCardState) -> some View {
        let suffix = state.isLocked ? ", " + AppLocalization.string("PRO") : ""
        return accessibilityLabel("\(name), \(subtitle)\(suffix)")
            .accessibilityHint(state.hint)
            .accessibilityValue(state.isActive ? state.title : AppLocalization.string("Not selected"))
            .accessibilityAddTraits(state.isSelected ? .isSelected : [])
    }
}

private struct SoundLibraryTile: View {
    @Environment(\.colorScheme) private var scheme
    let source: SoundSource
    let subtitle: String
    let state: LibraryCardState
    let compact: Bool
    let action: () -> Void

    private var dark: Bool { scheme == .dark }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 20, style: .continuous) }

    var body: some View {
        Button(action: action) {
            Group {
                switch source {
                case .noise(let kind): noiseCard(.style(for: kind))
                case .ambient(let kind): sceneCard(kind)
                case .unavailable: EmptyView()
                }
            }
            .multilineTextAlignment(.leading)
            .clipShape(shape)
            .overlay {
                if state.isActive {
                    shape.strokeBorder(DriftTheme.accent, lineWidth: 2)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .soundCardAccessibility(name: source.title, subtitle: subtitle, state: state)
        .accessibilityIdentifier("sound.\(source.sourceIdentifier)")
    }

    private func noiseCard(_ palette: NoiseWaveStyle) -> some View {
        let titleColor = dark ? palette.pale : palette.ink
        let detailColor = dark ? palette.base : palette.shade
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 4) {
                title
                    .padding(.top, 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                indicator(tint: dark ? palette.pale : palette.shade, fill: .white.opacity(dark ? 0.15 : 0.72))
            }
            .foregroundStyle(titleColor)
            detail.foregroundStyle(detailColor)
            if state.isLocked {
                previewBadge
                    .foregroundStyle(titleColor)
                    .background(dark ? palette.night.opacity(0.96) : .white.opacity(0.88), in: Capsule())
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 11)
        .padding(.top, 11)
        .padding(.bottom, state.isLocked ? 16 : (compact ? 34 : 40))
        .frame(maxWidth: .infinity, minHeight: compact ? 96 : 103, maxHeight: .infinity, alignment: .topLeading)
        .background {
            NoiseWaveArtwork(style: palette, height: state.isLocked ? 33 : (compact ? 45 : 51))
        }
    }

    private func sceneCard(_ kind: AmbientKind) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 4) {
                if state.isLocked {
                    previewBadge.background(.black.opacity(0.63), in: Capsule())
                }
                Spacer(minLength: 0)
                indicator(tint: Color(hex: 0x302D39), fill: .white.opacity(0.88))
            }
            Spacer(minLength: 5)
            VStack(alignment: .leading, spacing: 4) {
                title
                detail.foregroundStyle(.white.opacity(0.95))
            }
            .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
            .padding(.leading, 3)
        }
        .foregroundStyle(.white)
        .padding(11)
        .padding(.bottom, 2)
        .frame(maxWidth: .infinity, minHeight: compact ? 110 : 116, maxHeight: .infinity, alignment: .bottomLeading)
        .background {
            AmbientSceneBackdrop(kind: kind, isActive: state == .playing || state == .previewing)
        }
    }

    private var title: some View {
        Text(source.title)
            .font(.body.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
    }

    private var detail: some View {
        Text(subtitle)
            .font(.caption)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var previewBadge: some View {
        Text(verbatim: AppLocalization.string("PRO") + " · " + AppLocalization.string("30s"))
            .font(.caption2.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
    }

    private func indicator(tint: Color, fill: Color) -> some View {
        Image(systemName: state.symbol)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(state.isActive ? DriftTheme.onAccent : tint)
            .frame(width: 29, height: 29)
            .background(state.isActive ? DriftTheme.accent : fill, in: Circle())
            .accessibilityHidden(true)
    }
}

private struct AmbientSceneBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    let kind: AmbientKind
    let isActive: Bool

    var body: some View {
        ZStack {
            AmbientSceneArtwork(kind: kind)
            if isActive && !reduceMotion && phase == .active {
                AmbientMotionLayer(kind: kind)
                    .opacity(0.48)
            }
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.18),
                    .init(color: Color(hex: 0x100F20).opacity(0.32), location: 0.5),
                    .init(color: Color(hex: 0x0C0B19).opacity(0.85), location: 1)
                ],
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

                        if !reduceMotion {
                            AmbientMotionLayer(kind: kind)
                                .opacity(effectOpacity(for: kind))
                                .blendMode(.plusLighter)
                        }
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

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { timeline in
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
        // Ease the distant bolt in and out without flashing the whole screen.
        let cycle = time.truncatingRemainder(dividingBy: 15)
        if cycle < 2 {
            context.opacity = sin(cycle * .pi / 2) * 0.6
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
