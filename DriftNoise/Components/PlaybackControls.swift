import SwiftUI

struct PlayButton: View {
    let isPlaying: Bool
    var size: CGFloat = 64
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: size * 0.28, weight: .bold))
                .foregroundStyle(DriftTheme.background)
                .frame(width: size, height: size)
                .background(Color.primary, in: Circle())
                .shadow(color: .black.opacity(0.22), radius: 18, y: 10)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(AppLocalization.string(isPlaying ? "Pause" : "Play"))
        .accessibilityIdentifier("playback.toggle")
    }
}

struct MiniPlayer: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 12) {
            Button {
                model.selectedTab = .listen
            } label: {
                HStack(spacing: 12) {
                    FrequencyOrb(isPlaying: model.audio.isPlaying, size: 42)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.currentTitle)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Text(
                            model.sleepTimer.isActive
                                ? String(
                                    format: AppLocalization.string("%@ remaining"),
                                    model.sleepTimer.remainingText
                                )
                                : AppLocalization.string("Available offline")
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            PlayButton(isPlaying: model.audio.isPlaying, size: 44, action: model.togglePlayback)
        }
        .padding(12)
        .background(DriftTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(DriftTheme.hairline))
        .accessibilityElement(children: .contain)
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
