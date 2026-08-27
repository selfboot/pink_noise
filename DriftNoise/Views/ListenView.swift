import SwiftUI

struct ListenView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var purchases: PurchaseManager

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header

                VStack(spacing: 18) {
                    FrequencyOrb(
                        isPlaying: model.audio.isPlaying,
                        size: dynamicTypeSize.isAccessibilitySize ? 180 : 270
                    )
                    PlayButton(
                        isPlaying: model.audio.isPlaying,
                        size: dynamicTypeSize.isAccessibilitySize ? 58 : 64,
                        action: model.togglePlayback
                    )
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 22)
                .padding(.bottom, 20)

                secondaryControls

                quickListeningControls
                    .padding(.top, 12)

                SectionHeader(title: AppLocalization.string("For tonight"), actionTitle: AppLocalization.string("See all")) {
                    model.selectedTab = .sounds
                }
                .padding(.top, 24)
                .padding(.bottom, 12)

                Group {
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(spacing: 10) { presetButtons }
                    } else {
                        HStack(spacing: 10) { presetButtons }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 18)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .driftBackground()
        .accessibilityIdentifier("listen.screen")
    }

    private var quickListeningControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(AppLocalization.string("SOUND CHARACTER"))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !purchases.isPro {
                    Label("PRO", systemImage: "lock.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(DriftTheme.violet)
                }
            }

            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 8) { soundCharacterButtons }
                } else {
                    HStack(spacing: 8) { soundCharacterButtons }
                }
            }

            Button {
                model.playLastRoutine(isPro: purchases.isPro)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "moon.stars.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(DriftTheme.pink)
                        .frame(width: 36, height: 36)
                        .background(DriftTheme.pink.opacity(0.13), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(AppLocalization.string("Play last"))
                            .font(.subheadline.weight(.semibold))
                        Text(lastRoutineSummary)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "play.fill")
                        .font(.caption.weight(.bold))
                }
                .foregroundStyle(.primary)
                .padding(12)
                .background(DriftTheme.secondarySurface, in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("listen.playLast")
        }
        .padding(14)
        .background(DriftTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(DriftTheme.hairline))
    }

    @ViewBuilder
    private var soundCharacterButtons: some View {
        ForEach(SoundCharacterPreset.allCases) { preset in
            Button {
                model.requestSoundCharacter(preset, isPro: purchases.isPro)
            } label: {
                Label(preset.title, systemImage: preset.symbol)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .frame(height: dynamicTypeSize.isAccessibilitySize ? 50 : 40)
                    .foregroundStyle(
                        model.currentSoundCharacter == preset ? Color.white : Color.primary
                    )
                    .background(
                        model.currentSoundCharacter == preset
                            ? DriftTheme.violet
                            : DriftTheme.secondarySurface,
                        in: Capsule()
                    )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("listen.character.\(preset.rawValue)")
        }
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
                date.formatted(date: .omitted, time: .shortened)
            )
        }
    }

    @ViewBuilder
    private var secondaryControls: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: 8) { secondaryControlButtons }
        } else {
            HStack(spacing: 10) { secondaryControlButtons }
        }
    }

    @ViewBuilder
    private var secondaryControlButtons: some View {
        actionButton(
            symbol: "timer",
            identifier: "listen.timer",
            title: model.sleepTimer.isActive
                ? model.sleepTimer.remainingText
                : String(format: AppLocalization.string("%d min"), 60)
        ) { model.showTimer = true }
        actionButton(symbol: "slider.horizontal.3", identifier: "listen.studio", title: AppLocalization.string("Studio")) {
            model.showStudio = true
        }
        AirPlayRouteButton()
    }

    @ViewBuilder
    private var presetButtons: some View {
                    ForEach(ListeningPreset.allCases) { preset in
                        Button {
                            model.applyPreset(preset)
                            model.audio.play()
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Image(systemName: preset.symbol)
                                    .foregroundStyle(DriftTheme.pink)
                                Text(preset.name)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(preset.detail)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(DriftTheme.surface, in: RoundedRectangle(cornerRadius: 17))
                            .overlay(RoundedRectangle(cornerRadius: 17).stroke(DriftTheme.hairline))
                        }
                        .buttonStyle(.plain)
                    }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(greeting).font(.caption).foregroundStyle(.secondary)
                Text(model.currentTitle)
                    .font(.system(size: 31, weight: .bold, design: .rounded))
                    .tracking(-1)
                Text(model.currentSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
            }
        }
        .padding(.top, 10)
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: .now)
        return hour < 12
            ? AppLocalization.string("Good morning")
            : hour < 18
                ? AppLocalization.string("Good afternoon")
                : AppLocalization.string("Good evening")
    }

    private func actionButton(
        symbol: String,
        identifier: String,
        title: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .frame(height: 20)
                Text(title)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity)
            .frame(height: 64)
            .background(DriftTheme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(DriftTheme.hairline))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}
