import SwiftUI

struct DriftMasterVolumeSlider: View {
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    let identifier: String
    var compact = false

    var body: some View {
        @Bindable var audio = model.audio
        let percentage = audio.masterVolume.formatted(.percent.precision(.fractionLength(0)).locale(locale))

        HStack(spacing: 10) {
            Image(systemName: compact ? "speaker.fill" : audio.output.symbol(volume: audio.masterVolume))
                .frame(width: 22)
                .accessibilityHidden(true)
            Slider(value: $audio.masterVolume, in: SoundSceneSafety.masterVolumeRange)
                .tint(DriftTheme.accent)
                .driftSliderTrack()
                .frame(minHeight: 44)
                .accessibilityLabel(AppLocalization.string("Master volume"))
                .accessibilityValue(percentage)
                .accessibilityIdentifier(identifier)
            if compact {
                Image(systemName: "speaker.wave.3.fill")
                    .frame(width: 22)
                    .accessibilityHidden(true)
            } else {
                ZStack(alignment: .trailing) {
                    // Reserve the widest readout so the track stays still during a drag.
                    Text(1.0, format: .percent).hidden()
                    Text(percentage)
                }
                .monospacedDigit()
                .fixedSize()
                .accessibilityHidden(true)
            }
        }
        .font(.subheadline.weight(.medium))
    }
}

struct DriftSoundCharacterControls: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var purchases: PurchaseManager
    let identifierPrefix: String
    var onLocked: (() -> Void)?

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        let selectedPreset = model.currentSoundCharacter

        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text("SOUND CHARACTER")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(DriftTheme.subtle)
                if selectedPreset == nil && !model.layers.isEmpty {
                    Text("Custom")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DriftTheme.accent)
                        .accessibilityIdentifier("\(identifierPrefix).character.custom")
                }
                Spacer(minLength: 0)
                if !purchases.isPro {
                    Label("PRO", systemImage: "lock.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(DriftTheme.violetLabel)
                }
            }
            layout {
                ForEach(SoundCharacterPreset.allCases) { preset in
                    let selected = selectedPreset == preset
                    Button {
                        model.requestSoundCharacter(preset, isPro: purchases.isPro)
                        if !purchases.isPro { onLocked?() }
                    } label: {
                        Label(preset.title, systemImage: selected ? "checkmark" : preset.symbol)
                            .font(.caption.weight(.semibold))
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                            .minimumScaleFactor(0.85)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, minHeight: typeSize.isAccessibilitySize ? 50 : 44)
                            .foregroundStyle(selected ? DriftTheme.onAccent : Color.primary)
                            .background(
                                selected ? DriftTheme.accent : Color.clear,
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(model.layers.isEmpty)
                    .accessibilityLabel(preset.title)
                    .accessibilityHint(purchases.isPro ? "" : AppLocalization.string("Unlock Pro"))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("\(identifierPrefix).character.\(preset.rawValue)")
                }
            }
            .padding(4)
            .background(DriftTheme.secondarySurface, in: RoundedRectangle(cornerRadius: 26))
        }
    }
}

struct DriftPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    var isLoading = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle((isEnabled || isLoading) ? DriftTheme.primaryActionForeground : DriftTheme.subtle)
            .background((isEnabled || isLoading) ? DriftTheme.primaryActionBackground : DriftTheme.secondarySurface,
                        in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

struct DriftPrimaryButton: View {
    let title: String
    var isLoading = false
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if isLoading {
                ProgressView().tint(DriftTheme.primaryActionForeground)
            } else {
                Text(title).fontWeight(.bold)
            }
        }
        .buttonStyle(DriftPrimaryButtonStyle(isLoading: isLoading))
        .accessibilityLabel(title)
        .disabled(disabled || isLoading)
    }
}

struct SectionHeader: View {
    let title: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(DriftTheme.accent)
                        .multilineTextAlignment(.trailing)
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
            }
        }
    }
}
