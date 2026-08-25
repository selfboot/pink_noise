import SwiftUI

struct NoiseTile: View {
    let kind: NoiseKind
    let selected: Bool
    let isUnlocked: Bool
    let isPreviewing: Bool
    let isPlaying: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Image(systemName: kind.symbol)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(kind.color)
                        .frame(width: 46, height: 46)
                        .background(kind.color.opacity(0.15), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    Spacer()
                    if kind.isPro && !isUnlocked {
                        Label("PRO", systemImage: "lock.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(DriftTheme.violet)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(DriftTheme.violet.opacity(0.12), in: Capsule())
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(kind.displayName)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(kind.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                HStack(spacing: 6) {
                    Capsule()
                        .fill(kind.color)
                        .frame(width: selected || isPreviewing ? 28 : 14, height: 5)
                    Text(statusText)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(selected || isPreviewing ? kind.color : .secondary)
                    Spacer()
                    Image(systemName: actionSymbol)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(selected || isPreviewing ? Color.white : kind.color)
                        .frame(width: 30, height: 30)
                        .background(
                            selected || isPreviewing ? kind.color : kind.color.opacity(0.14),
                            in: Circle()
                        )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: 150, alignment: .top)
            .padding(15)
            .background {
                LinearGradient(
                    colors: [kind.color.opacity(0.16), DriftTheme.surface, DriftTheme.surface],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(
                        selected || isPreviewing ? kind.color : DriftTheme.hairline,
                        lineWidth: selected || isPreviewing ? 2 : 1
                    )
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("sound.noise.\(kind.rawValue)")
        .accessibilityLabel("\(kind.displayName), \(kind.subtitle)\(kind.isPro && !isUnlocked ? ", Pro" : "")")
        .accessibilityHint(kind.isPro && !isUnlocked ? "Plays a 30-second preview" : "Selects this sound")
        .accessibilityValue(
            isPreviewing
                ? "Previewing"
                : selected && isPlaying ? "Playing" : selected ? "Selected" : "Not selected"
        )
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
        return "Tap to listen"
    }
}
