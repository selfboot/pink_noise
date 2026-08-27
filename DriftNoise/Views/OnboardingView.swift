import SwiftUI

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var intents: Set<ListeningIntent> = [.sleep]
    @State private var primaryIntent: ListeningIntent = .sleep
    @State private var step = 0
    @State private var preferredNoise: NoiseKind = .pink

    init() {
        _step = State(initialValue: ProcessInfo.processInfo.arguments.contains("-driftOnboardingPreference") ? 1 : 0)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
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
                            intent: resolvedIntent,
                            preferredNoise: step > 0 ? preferredNoise : nil
                        )
                    }
                    .accessibilityIdentifier("onboarding.skip")
                        .foregroundStyle(DriftTheme.pink)
                        .frame(minHeight: 44)
                }

                HStack(spacing: 6) {
                    ForEach(0..<2, id: \.self) { index in
                        Capsule()
                            .fill(index == step ? DriftTheme.actionPink : DriftTheme.hairline)
                            .frame(width: index == step ? 24 : 8, height: 4)
                    }
                }
                .frame(maxWidth: .infinity)
                .animation(.easeOut(duration: 0.2), value: step)
                .accessibilityHidden(true)

                Group {
                    if step == 0 { intentStep } else { preferenceStep }
                }
                .transition(.opacity.combined(with: .move(edge: step == 0 ? .leading : .trailing)))
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 36)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .minHeight(UIScreen.main.bounds.height - 72)
        }
        .scrollIndicators(.hidden)
        .safeAreaPadding(.bottom, 10)
        .driftBackground()
        .accessibilityIdentifier("onboarding.screen")
    }

    private var intentStep: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 10)
            FrequencyOrb(isPlaying: true, size: 200)
                .padding(.vertical, 16)

            Text("FIND YOUR QUIET")
                .font(.caption2.weight(.semibold))
                .tracking(1.4)
                .foregroundStyle(.secondary)
            Text("What do you need\nright now?")
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .tracking(-1.2)
                .multilineTextAlignment(.center)
                .padding(.top, 7)
            Text("Choose a feeling. You can change everything later.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 9)

            HStack(spacing: 10) {
                ForEach(ListeningIntent.allCases) { option in
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) {
                            if intents.contains(option), intents.count > 1 {
                                intents.remove(option)
                                if primaryIntent == option {
                                    primaryIntent = ListeningIntent.allCases.first(where: intents.contains) ?? .sleep
                                }
                            } else {
                                intents.insert(option)
                                primaryIntent = option
                            }
                        }
                    } label: {
                        VStack(spacing: 10) {
                            Image(systemName: option.symbol).font(.title3)
                            Text(option.title).font(.caption.weight(.medium))
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 92)
                        .background(
                            intents.contains(option) ? DriftTheme.pink.opacity(0.20) : DriftTheme.surface,
                            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 20)
                                .stroke(intents.contains(option) ? DriftTheme.pink.opacity(0.65) : DriftTheme.hairline)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(intents.contains(option) ? .isSelected : [])
                }
            }
            .padding(.vertical, 18)

            DriftPrimaryButton(title: AppLocalization.string("Continue")) {
                withAnimation(.easeInOut) { step = 1 }
                model.selectNoise(preferredNoise, isPro: true)
            }

            privacyFooter
        }
    }

    private var preferenceStep: some View {
        VStack(spacing: 0) {
            FrequencyOrb(isPlaying: model.audio.isPlaying, size: 184)
                .padding(.vertical, 14)
            Text("SHAPE THE SOUND")
                .font(.caption2.weight(.semibold))
                .tracking(1.4)
                .foregroundStyle(.secondary)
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
            .padding(.vertical, 18)

            DriftPrimaryButton(title: AppLocalization.string("Start listening")) {
                model.completeOnboarding(intent: resolvedIntent, preferredNoise: preferredNoise)
            }
            Text("Start low and keep the volume comfortable.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.top, 12)
            privacyFooter
        }
    }

    private func preferenceButton(_ kind: NoiseKind, title: String, detail: String) -> some View {
        Button {
            preferredNoise = kind
            model.selectNoise(kind, isPro: true)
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
            .padding(.top, 14)
            .padding(.bottom, 8)
    }

    private var resolvedIntent: ListeningIntent {
        intents.contains(primaryIntent) ? primaryIntent : intents.first ?? .sleep
    }
}

private extension View {
    func minHeight(_ height: CGFloat) -> some View {
        frame(minHeight: height)
    }
}
