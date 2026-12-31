import SwiftUI

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selectedIntent: ListeningIntent = .sleep
    @State private var step = 0
    @State private var preferredNoise = ListeningIntent.sleep.initialNoise

    init() {
        _step = State(initialValue: ProcessInfo.processInfo.arguments.contains("-driftOnboardingPreference") ? 1 : 0)
    }

    var body: some View {
        GeometryReader { viewport in
            ScrollView {
                VStack(spacing: 0) {
                    navigation
                    Group {
                        if step == 0 { intentStep } else { preferenceStep }
                    }
                    .transition(.opacity.combined(with: .move(edge: step == 0 ? .leading : .trailing)))
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity, minHeight: viewport.size.height)
            }
            .scrollIndicators(.hidden)
            .clipped()
            .accessibilityIdentifier("onboarding.screen")
        }
        .driftBackground()
    }

    private var navigation: some View {
        HStack {
            if step > 0 {
                Button {
                    withAnimation(.easeInOut) { step = 0 }
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Back")
            }
            Spacer()
            Button("Skip") {
                model.completeOnboarding(
                    intent: selectedIntent,
                    preferredNoise: step > 0 ? preferredNoise : nil
                )
            }
            .accessibilityIdentifier("onboarding.skip")
            .foregroundStyle(DriftTheme.accent)
            .frame(minHeight: 44)
        }
    }

    private var intentStep: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 18)
            FrequencyOrb(isPlaying: true, size: dynamicTypeSize.isAccessibilitySize ? 140 : 230)
                .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 10 : 26)

            Text("FIND YOUR QUIET")
                .font(.caption2.weight(.semibold))
                .tracking(1.4)
                .foregroundStyle(DriftTheme.subtle)
                .multilineTextAlignment(.center)
            Text("What do you need\nright now?")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .tracking(-1.2)
                .multilineTextAlignment(.center)
                .padding(.top, 7)
            Text("Pick one to get started. You can change the sounds later.")
                .font(.subheadline)
                .foregroundStyle(DriftTheme.subtle)
                .multilineTextAlignment(.center)
                .padding(.top, 9)

            intentOptions
                .padding(.vertical, 24)

            DriftPrimaryButton(title: AppLocalization.string("Continue")) {
                withAnimation(.easeInOut) { step = 1 }
                model.previewOnboarding(intent: selectedIntent, preferredNoise: preferredNoise)
            }

            privacyFooter
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var intentOptions: some View {
        let column = VStack(spacing: 10) { intentButtons(stacked: true) }
        if dynamicTypeSize.isAccessibilitySize {
            column
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { intentButtons(stacked: false) }
                column
            }
        }
    }

    private func intentButtons(stacked: Bool) -> some View {
        ForEach(ListeningIntent.allCases) { option in
            let selected = selectedIntent == option
            Button {
                guard selectedIntent != option else { return }
                selectedIntent = option
                preferredNoise = option.initialNoise
            } label: {
                VStack(spacing: 10) {
                    if !stacked {
                        Image(systemName: option.symbol).font(.title3)
                            .foregroundStyle(selected ? DriftTheme.accent : DriftTheme.subtle)
                            .accessibilityHidden(true)
                    }
                    Text(option.title)
                        .font(.subheadline.weight(selected ? .semibold : .medium))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: !stacked, vertical: true)
                }
                .padding(10)
                .padding(.horizontal, stacked ? 30 : 0)
                .frame(maxWidth: .infinity, minHeight: stacked ? 56 : 92)
                .background(
                    selected ? DriftTheme.accent.opacity(0.13) : DriftTheme.surface,
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 20)
                        .strokeBorder(selected ? DriftTheme.accent : DriftTheme.hairline,
                                      lineWidth: selected ? 1.5 : 1)
                }
                .overlay(alignment: stacked ? .trailing : .topTrailing) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: stacked ? 20 : 16, weight: .semibold))
                            .foregroundStyle(DriftTheme.onAccent, DriftTheme.accent)
                            .padding(stacked ? 13 : 9)
                            .accessibilityHidden(true)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("onboarding.intent.\(option.rawValue)")
        }
    }

    private var preferenceStep: some View {
        VStack(spacing: 0) {
            FrequencyOrb(isPlaying: model.audio.isPlaying,
                         size: dynamicTypeSize.isAccessibilitySize ? 130 : 210,
                         kind: preferredNoise)
                .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 10 : 22)
            Text("SHAPE THE SOUND")
                .font(.caption2.weight(.semibold))
                .tracking(1.4)
                .foregroundStyle(DriftTheme.subtle)
                .multilineTextAlignment(.center)
            Text("How should it feel?")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .multilineTextAlignment(.center)
                .padding(.top, 7)
            Text("Tap to preview. Every choice works fully offline.")
                .font(.subheadline)
                .foregroundStyle(DriftTheme.subtle)
                .multilineTextAlignment(.center)
                .padding(.top, 9)

            VStack(spacing: 10) {
                preferenceButton(.white, title: AppLocalization.string("Bright"), detail: AppLocalization.string("Crisp and even"))
                preferenceButton(.pink, title: AppLocalization.string("Balanced"), detail: AppLocalization.string("Soft and steady"))
                preferenceButton(.brown, title: AppLocalization.string("Deep"), detail: AppLocalization.string("Low and grounded"))
            }
            .padding(.vertical, 24)

            DriftPrimaryButton(title: AppLocalization.string("Start listening")) {
                model.completeOnboarding(intent: selectedIntent, preferredNoise: preferredNoise)
            }
            Text("Start low and keep the volume comfortable.")
                .font(.caption2)
                .foregroundStyle(DriftTheme.subtle)
                .multilineTextAlignment(.center)
                .padding(.top, 12)
            privacyFooter
        }
    }

    private func preferenceButton(_ kind: NoiseKind, title: String, detail: String) -> some View {
        let selected = preferredNoise == kind
        let ink = DriftTheme.symbolColor(kind.color)
        return Button {
            preferredNoise = kind
            model.previewOnboarding(intent: selectedIntent, preferredNoise: kind)
        } label: {
            HStack(spacing: 14) {
                Circle().fill(kind.color).frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    Text(detail).font(.caption).foregroundStyle(DriftTheme.subtle)
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "play.circle")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(ink)
                    .accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .padding(14)
            .background(DriftTheme.surface, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(
                selected ? ink : DriftTheme.hairline,
                lineWidth: selected ? 1.5 : 1
            ))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("onboarding.noise.\(kind.rawValue)")
    }

    private var privacyFooter: some View {
        Text("Offline · No account · No ads")
            .font(.caption2)
            .foregroundStyle(DriftTheme.subtle)
            .multilineTextAlignment(.center)
            .padding(.top, 14)
    }
}
