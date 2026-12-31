import SwiftUI

/// Present a short name for familiar combinations while keeping their actual
/// sources visible. The engine and saved scenes retain their own titles.
struct ListeningInfo {
    // Build preset layers once. Generating fresh layer IDs on every timer tick is unnecessary.
    @MainActor private static let presetSources = ListeningPreset.allCases.map {
        (preset: $0, sources: $0.layers.map(\.source))
    }

    let title: String
    let detail: String
    let color: NoiseKind

    @MainActor
    init(model: AppModel) {
        let sources = model.layers.filter(\.isAudible).map(\.source)
        if case let .noise(kind) = model.previewingSource {
            color = kind
        } else {
            color = sources.compactMap { source -> NoiseKind? in
                if case let .noise(kind) = source { return kind }
                return nil
            }.first ?? .blue
        }

        if let preview = model.previewingSource {
            title = preview.title
            detail = AppLocalization.string("Previewing")
        } else if sources.isEmpty {
            title = model.currentTitle
            detail = AppLocalization.string("Unmute or turn up a layer to hear this mix.")
        } else if model.activeSceneIdentifier != nil {
            title = model.currentTitle
            detail = sources.map(\.title).joined(separator: " · ")
        } else if sources.count == 1 {
            title = sources[0].title
            switch sources[0] {
            case let .noise(kind): detail = kind.subtitle
            case let .ambient(kind): detail = kind.subtitle
            case .unavailable: detail = AppLocalization.string("Unavailable sound")
            }
        } else {
            let preset = Self.presetSources.first { $0.sources == sources }?.preset
            title = model.onboardingTitle ?? preset?.name
                ?? String(format: AppLocalization.string("%d-layer mix"), sources.count)
            detail = sources.map(\.title).joined(separator: " · ")
        }
    }
}

struct PlayButton: View {
    @Environment(\.colorScheme) private var colorScheme
    let isPlaying: Bool
    var size: CGFloat = 64
    var isPreviewing = false
    var secondary = false
    let action: () -> Void

    var body: some View {
        let large = size >= 64
        let base = secondary ? DriftTheme.secondarySurface : DriftTheme.accent
        let fill = large && colorScheme == .dark
            ? [Color(red: 0.98, green: 0.86, blue: 0.92), Color(red: 0.80, green: 0.71, blue: 0.98)]
            : [base, base]
        Button(action: action) {
            Image(systemName: isPreviewing ? "stop.fill" : (isPlaying ? "pause.fill" : "play.fill"))
                .font(.system(size: size * 0.36, weight: .semibold))
                .offset(x: isPlaying || isPreviewing ? 0 : size * 0.025)
                .foregroundStyle(secondary ? DriftTheme.accent : DriftTheme.onAccent)
                .frame(width: size, height: size)
                .background(LinearGradient(colors: fill, startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                .shadow(color: DriftTheme.accent.opacity(large ? 0.17 : 0), radius: 18, y: 6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(AppLocalization.string(isPreviewing ? "Stop preview" : (isPlaying ? "Pause" : "Play")))
        .accessibilityIdentifier("playback.toggle")
    }
}

struct MiniPlayer: View {
    @Environment(AppModel.self) private var model
    @EnvironmentObject private var purchases: PurchaseManager
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    private var inLibrary: Bool { model.selectedTab == .sounds }

    var body: some View {
        let info = ListeningInfo(model: model)
        let preview = model.previewingSource
        HStack(spacing: 6) {
            if let preview, let end = model.previewEndsAt {
                cover
                VStack(alignment: .leading, spacing: 3) {
                    Text(preview.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Text(timerInterval: min(Date(), end)...end, countsDown: true, showsHours: false)
                        .monospacedDigit()
                        .font(.caption)
                        .foregroundStyle(DriftTheme.subtle)
                        .accessibilityIdentifier("sounds.preview.remaining")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    model.selectLibrarySource(preview, isPro: purchases.isPro)
                } label: {
                    Text("Unlock Pro")
                        .font(.caption.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("sounds.preview.unlock")
            } else {
                Button {
                    model.selectedTab = .listen
                } label: {
                    HStack(spacing: 10) {
                        cover
                        VStack(alignment: .leading, spacing: 3) {
                            Text(info.title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Text(model.sleepTimer.isActive
                                 ? String(format: AppLocalization.string("%@ remaining"), model.sleepTimer.remainingText)
                                 : info.detail)
                                .font(.caption)
                                .foregroundStyle(DriftTheme.subtle)
                                .lineLimit(2)
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("miniPlayer.listen")

                // The library's fixed header already provides a Studio shortcut.
                if !inLibrary || typeSize.isAccessibilitySize || verticalSizeClass == .compact {
                    Button { model.showStudio = true } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.title3)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AppLocalization.string("Studio"))
                    .accessibilityIdentifier("miniPlayer.studio")
                }
            }
            PlayButton(isPlaying: model.audio.isPlaying, size: 44, isPreviewing: preview != nil, action: model.togglePlayback)
                .accessibilityValue(info.title)
                .disabled(!model.canTogglePlayback)
                .opacity(model.canTogglePlayback ? 1 : 0.5)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(9)
        .driftPanel(radius: 22)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var cover: some View {
        if !typeSize.isAccessibilitySize {
            SoundThumbnail(source: model.previewingSource ?? NowPlayingPresentation.coverSource(for: model.layers))
        }
    }
}

struct RoundIconButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 44, height: 44)
                .background(DriftTheme.surface, in: Circle())
                .overlay(Circle().stroke(DriftTheme.hairline))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Shortcuts to the same three mixes on Listen and Saved.
struct RecommendedScenes: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme
    let play: (ListeningPreset) -> Void

    var body: some View {
        let stacked = typeSize >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            ForEach(ListeningPreset.allCases) { preset in
                Button { play(preset) } label: {
                    card(for: preset, stacked: stacked)
                }
                .buttonStyle(.plain)
                .accessibilityHint(AppLocalization.string("Play"))
                .accessibilityIdentifier("recommendation.\(preset.rawValue)")
            }
        }
    }

    private func card(for preset: ListeningPreset, stacked: Bool) -> some View {
        let kind: NoiseKind = switch preset {
        case .deepRest: .brown
        case .softFocus: .pink
        case .quietCabin: .white
        }
        let palette = NoiseWaveStyle.style(for: kind)
        let layout = stacked
            ? AnyLayout(HStackLayout(spacing: 12))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 9))
        return layout {
            Image(systemName: preset.symbol)
                .font(.system(size: 17, weight: .semibold))
                .frame(height: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(preset.name)
                    .font(.subheadline.weight(.semibold))
                Text(preset.detail)
                    .font(.caption2)
                    .foregroundStyle(scheme == .dark ? palette.pale : palette.shade)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.leading)
        .foregroundStyle(scheme == .dark ? .white : palette.ink)
        .padding(12)
        .padding(.bottom, stacked ? 14 : 22)
        .frame(maxWidth: .infinity, maxHeight: stacked ? nil : .infinity, alignment: .topLeading)
        .background { NoiseWaveArtwork(style: palette, height: stacked ? 21 : 33) }
        .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
    }
}
