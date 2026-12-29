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
            title = preset?.name ?? String(format: AppLocalization.string("%d-layer mix"), sources.count)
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

    var body: some View {
        let info = ListeningInfo(model: model)
        let preview = model.previewingSource
        HStack(spacing: 6) {
            if let preview, let end = model.previewEndsAt {
                cover(info)
                VStack(alignment: .leading, spacing: 3) {
                    Text(preview.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Text(timerInterval: min(Date(), end)...end, countsDown: true, showsHours: false)
                        .monospacedDigit()
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
                        cover(info)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(info.title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Text(model.sleepTimer.isActive
                                 ? String(format: AppLocalization.string("%@ remaining"), model.sleepTimer.remainingText)
                                 : info.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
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

                Button { model.showStudio = true } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AppLocalization.string("Studio"))
                .accessibilityIdentifier("miniPlayer.studio")
            }
            PlayButton(isPlaying: model.audio.isPlaying, size: 44, isPreviewing: preview != nil, action: model.togglePlayback)
                .accessibilityValue(info.title)
                .disabled(!model.canTogglePlayback)
                .opacity(model.canTogglePlayback ? 1 : 0.5)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(9)
        .background(DriftTheme.secondarySurface, in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(DriftTheme.hairline))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func cover(_ info: ListeningInfo) -> some View {
        if !typeSize.isAccessibilitySize {
            if let kind = model.visualAmbient {
                Image(kind.sceneAssetName)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 46, height: 46)
                    .clipShape(RoundedRectangle(cornerRadius: 13))
                    .accessibilityHidden(true)
            } else {
                FrequencyOrb(isPlaying: false, size: 46, kind: info.color)
            }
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
