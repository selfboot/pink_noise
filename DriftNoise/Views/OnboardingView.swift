import SwiftUI

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selectedIntent: ListeningIntent = .sleep
    @State private var step = 0
    @State private var preferredNoise: NoiseKind = .pink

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
            FrequencyOrb(isPlaying: true, size: 230)
                .padding(.vertical, 26)

            Text("FIND YOUR QUIET")
                .font(.caption2.weight(.semibold))
                .tracking(1.4)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text("What do you need\nright now?")
                .font(.system(size: 36, weight: .bold, design: .rounded))
                .tracking(-1.2)
                .multilineTextAlignment(.center)
                .padding(.top, 7)
            Text("Pick one to get started. You can change the sounds later.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 9)

            intentOptions
                .padding(.vertical, 24)

            DriftPrimaryButton(title: AppLocalization.string("Continue")) {
                withAnimation(.easeInOut) { step = 1 }
                model.previewOnboarding(intent: selectedIntent, preferredNoise: preferredNoise)
            }

            privacyFooter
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
                withAnimation(.easeOut(duration: 0.2)) { selectedIntent = option }
            } label: {
                VStack(spacing: 10) {
                    if !stacked {
                        Image(systemName: option.symbol).font(.title3)
                            .accessibilityHidden(true)
                    }
                    Text(option.title)
                        .font(.caption.weight(.medium))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: !stacked, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, minHeight: stacked ? 56 : 92)
                .background(
                    selected ? DriftTheme.accent.opacity(0.20) : DriftTheme.surface,
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(selected ? DriftTheme.accent.opacity(0.65) : DriftTheme.hairline)
                }
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("onboarding.intent.\(option.rawValue)")
        }
    }

    private var preferenceStep: some View {
        VStack(spacing: 0) {
            FrequencyOrb(isPlaying: model.audio.isPlaying, size: 210)
                .padding(.vertical, 22)
            Text("SHAPE THE SOUND")
                .font(.caption2.weight(.semibold))
                .tracking(1.4)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text("How should it feel?")
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .multilineTextAlignment(.center)
                .padding(.top, 7)
            Text("Tap to preview. Every choice works fully offline.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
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
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 12)
            privacyFooter
        }
    }

    private func preferenceButton(_ kind: NoiseKind, title: String, detail: String) -> some View {
        Button {
            preferredNoise = kind
            model.previewOnboarding(intent: selectedIntent, preferredNoise: kind)
        } label: {
            HStack(spacing: 14) {
                Circle().fill(kind.color).frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: preferredNoise == kind ? "checkmark.circle.fill" : "play.circle")
                    .foregroundStyle(kind.color)
            }
            .padding(14)
            .background(DriftTheme.surface, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(
                preferredNoise == kind ? kind.color : DriftTheme.hairline,
                lineWidth: preferredNoise == kind ? 2 : 1
            ))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(preferredNoise == kind ? .isSelected : [])
    }

    private var privacyFooter: some View {
        Text("Offline · No account · No ads")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.top, 14)
    }
}
