import SwiftUI

struct ListenView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var purchases: PurchaseManager
    @State private var showSave = false
    @State private var controlsVisible = false

    var body: some View {
        GeometryReader { geometry in
            let visibleThreshold = geometry.size.height - 48
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        player(in: geometry.size, proxy: proxy)
                            .id("listen.player")
                        quickListeningControls(proxy)
                            .id("listen.controls")
                            .onGeometryChange(for: Bool.self) { frame in
                                frame.frame(in: .scrollView).minY < visibleThreshold
                            } action: { controlsVisible = $0 }
                        SectionHeader(title: AppLocalization.string("For tonight"), actionTitle: AppLocalization.string("Open sound library")) {
                            model.selectedTab = .sounds
                        }
                        .padding(.top, 12)
                        .padding(.bottom, 2)

                        RecommendedScenes { preset in
                            model.requestPreset(preset, isPro: purchases.isPro)
                            revealTransport(proxy)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .accessibilityIdentifier("listen.screen")
            }
        }
        .sceneSaveDialog(isPresented: $showSave)
        .background {
            RadialGradient(
                colors: colorScheme == .dark
                    ? [Color(red: 0.20, green: 0.13, blue: 0.22), DriftTheme.background]
                    : [Color(red: 1, green: 0.92, blue: 0.94), DriftTheme.background],
                center: UnitPoint(x: 0.5, y: 0.35), startRadius: 0, endRadius: 460
            )
            .ignoresSafeArea()
        }
    }

    private func player(in available: CGSize, proxy: ScrollViewProxy) -> some View {
        let compact = available.height < 600
        let size = dynamicTypeSize.isAccessibilitySize ? 148 :
            min(490, max(144, available.width - 20), max(144, available.height - (compact ? 290 : 356)))
        let info = ListeningInfo(model: model)

        return VStack(spacing: 0) {
            header
            Spacer(minLength: 0)
            Button(action: model.togglePlayback) {
                ListeningStarMap(
                    audio: model.audio,
                    kind: info.color,
                    enabled: canAnimateStarMap
                )
                .frame(width: size, height: size)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, -24)
            .accessibilityLabel(AppLocalization.string(model.audio.isPlaying ? "Pause" : "Play"))
            .accessibilityValue(info.title)
            .accessibilityIdentifier("listen.artwork")
            .disabled(!model.canTogglePlayback)

            VStack(spacing: 7) {
                Text(info.title)
                    .font(.largeTitle.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(info.detail)
                    .font(.subheadline)
                    .foregroundStyle(DriftTheme.subtle)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("listen.nowPlaying")

            DriftMasterVolumeSlider(identifier: "listen.masterVolume", compact: true)
                .foregroundStyle(DriftTheme.subtle)
                .padding(.horizontal, compact ? 0 : 12)
                .padding(.top, compact ? 8 : 24)
                .padding(.bottom, compact ? 8 : 18)

            transport(title: info.title, size: compact ? 68 : 80)
                .id("listen.transport")
            Spacer(minLength: compact ? 0 : 4)
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.32)) {
                    proxy.scrollTo(controlsVisible ? "listen.player" : "listen.controls", anchor: .top)
                }
            } label: {
                HStack(spacing: 6) {
                    Text(AppLocalization.string(controlsVisible ? "Back to player" : "Tone and recommendations"))
                    Image(systemName: controlsVisible ? "chevron.up" : "chevron.down")
                        .font(.caption2.bold())
                        .accessibilityHidden(true)
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(DriftTheme.subtle)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("listen.more")
        }
        .frame(minHeight: available.height)
    }

    private var canAnimateStarMap: Bool {
        model.audio.isPlaying && (model.hasAudibleMix || model.previewingSource != nil)
            && !showSave && !model.showStudio && !model.showTimer && !model.showPaywall && !model.showSettings
    }

    private var header: some View {
        HStack(spacing: 4) {
            HStack(spacing: 2.5) {
                ForEach([6, 14, 21, 13, 8, 5], id: \.self) { height in
                    Capsule().frame(width: 2.8, height: CGFloat(height))
                }
            }
            .foregroundStyle(DriftTheme.accent)
            .rotationEffect(.degrees(-12))
            .transformEffect(CGAffineTransform(a: 1, b: 0, c: -0.44, d: 1, tx: 5, ty: 0))
            .accessibilityHidden(true)
            Text(verbatim: "Drift")
                .font(.title.bold())
                .tracking(-1)
            Spacer()
            AirPlayRouteButton()
            Button { showSave = true } label: {
                Image(systemName: model.activeSceneIdentifier == nil ? "heart" : "heart.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(model.activeSceneIdentifier == nil ? Color.primary : DriftTheme.accent)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .disabled(model.layers.isEmpty)
            .accessibilityIdentifier("listen.save")
            .accessibilityLabel(AppLocalization.string("Save scene"))
        }
        .padding(.trailing, -8)
        .frame(minHeight: 50)
    }

    private func transport(title: String, size: CGFloat) -> some View {
        let active = model.sleepTimer.isActive
        return HStack(spacing: 8) {
            actionButton(
                symbol: active ? "timer" : "moon.stars",
                title: active ? model.sleepTimer.remainingText : AppLocalization.string("Sleep timer shortcut")
            ) { model.showTimer = true }
            .accessibilityIdentifier("listen.timer")
            .accessibilityLabel(AppLocalization.string("Timer"))
            .accessibilityValue(active ? model.sleepTimer.remainingText : AppLocalization.string("Off"))

            PlayButton(isPlaying: model.audio.isPlaying, size: size, action: model.togglePlayback)
                .accessibilityValue(title)
                .disabled(!model.canTogglePlayback)
                .opacity(model.canTogglePlayback ? 1 : 0.5)

            actionButton(symbol: "slider.horizontal.3", title: AppLocalization.string("Mix")) {
                model.showStudio = true
            }
            .accessibilityIdentifier("listen.studio")
            .accessibilityLabel(AppLocalization.string("Studio"))
        }
        .frame(maxWidth: 308)
    }

    private func actionButton(symbol: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 21))
                    .frame(height: 24)
                Text(title)
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(DriftTheme.subtle)
                    .minimumScaleFactor(0.8)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
            .frame(maxWidth: .infinity, minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func revealTransport(_ proxy: ScrollViewProxy) {
        guard model.audio.isPlaying else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) {
            proxy.scrollTo("listen.transport", anchor: .center)
        }
    }

    private func quickListeningControls(_ proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            DriftSoundCharacterControls(identifierPrefix: "listen")

            Button {
                model.playLastRoutine(isPro: purchases.isPro)
                revealTransport(proxy)
            } label: {
                HStack(spacing: 12) {
                    if !dynamicTypeSize.isAccessibilitySize {
                        Image(systemName: "moon.stars.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(DriftTheme.accent)
                            .frame(width: 36, height: 36)
                            .background(DriftTheme.accent.opacity(0.13), in: Circle())
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(quickTimerTitle)
                            .font(.subheadline.weight(.semibold))
                        Text(lastRoutineSummary)
                            .font(.caption2)
                            .foregroundStyle(DriftTheme.subtle)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if !dynamicTypeSize.isAccessibilitySize {
                        Image(systemName: model.audio.isPlaying ? "timer" : "play.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(DriftTheme.accent)
                            .accessibilityHidden(true)
                    }
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(DriftTheme.secondarySurface, in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("listen.playLast")
            .disabled(!model.hasAudibleMix)
            .opacity(model.hasAudibleMix ? 1 : 0.5)
        }
        .padding(14)
        .driftPanel(radius: 20)
    }

    private var quickTimerTitle: String {
        if model.sleepTimer.isActive {
            return AppLocalization.string(model.audio.isPlaying ? "Replace timer" : "Play and replace timer")
        }
        return AppLocalization.string(model.audio.isPlaying ? "Start timer" : "Play with timer")
    }

    private var lastRoutineSummary: String {
        guard let routine = model.lastTimerRoutine else {
            return AppLocalization.string("Current mix · 60 min")
        }
        switch routine.mode {
        case .duration:
            return String(
                format: AppLocalization.string("Current mix · %d min"),
                routine.minutes ?? 60
            )
        case .clockTime:
            let date = routine.nextEndDate()
            return String(
                format: AppLocalization.string("Current mix · until %@"),
                model.appLanguage.shortTime(date)
            )
        }
    }
}
