import SwiftUI

struct PaywallView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var purchases: PurchaseManager
    @State private var restoreMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                HStack {
                    RoundIconButton(symbol: "xmark", label: AppLocalization.string("Close")) {
                        guard purchases.purchaseState != .purchasing else { return }
                        if purchases.purchaseState != .pending {
                            model.cancelPendingPremiumAction()
                        }
                        dismiss()
                    }
                    .accessibilityIdentifier("paywall.close")
                    Spacer()
                    Text("DRIFT PRO")
                        .font(.caption2.weight(.bold))
                        .tracking(1.4)
                        .foregroundStyle(DriftTheme.violet)
                    Spacer()
                    Color.clear.frame(width: 44, height: 44)
                }

                FrequencyOrb(isPlaying: true, size: 118)
                    .padding(.top, 12)

                Text("Keep it simple.\nKeep it yours.")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .tracking(-1.1)
                    .multilineTextAlignment(.center)
                    .padding(.top, 22)
                Text("More control, still private. Pay once and keep every Pro feature.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 10)

                VStack(spacing: 14) {
                    benefit("waveform.path", title: AppLocalization.string("All noise colors"), detail: AppLocalization.string("Green, Grey, Blue and future generators"))
                    benefit("slider.horizontal.3", title: AppLocalization.string("Three-layer Studio"), detail: AppLocalization.string("Shape tone, warmth and stereo width"))
                    benefit("bookmark", title: AppLocalization.string("Unlimited scenes"), detail: AppLocalization.string("Save a quiet place for every moment"))
                    benefit("command", title: AppLocalization.string("Shortcuts"), detail: AppLocalization.string("Start a scene with Siri or the Shortcuts app"))
                }
                .padding(.vertical, 24)

                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Drift Pro").font(.headline)
                        Text("One-time purchase · No subscription")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(purchases.localizedPrice).font(.title3.bold())
                }
                .padding(15)
                .background(DriftTheme.surface, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(DriftTheme.hairline))

                if let message = purchases.configurationMessage {
                    Label(message, systemImage: "wrench.and.screwdriver")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 12)
                } else if let error = purchases.errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(.top, 12)
                } else if purchases.purchaseState == .pending {
                    Label("Purchase pending approval", systemImage: "clock")
                        .font(.caption)
                        .foregroundStyle(DriftTheme.amber)
                        .padding(.top, 12)
                }

                DriftPrimaryButton(
                    title: purchaseButtonTitle,
                    isLoading: purchases.isLoading,
                    disabled: purchases.isPro
                        || purchases.purchaseState == .pending
                        || !purchases.isConfigured
                        || purchases.lifetimePackage == nil
                ) {
                    Task {
                        switch await purchases.purchaseLifetime() {
                        case .purchased:
                            model.completePendingPremiumAction()
                            model.toastMessage = AppLocalization.string("Drift Pro unlocked")
                            dismiss()
                        case .pending:
                            model.toastMessage = AppLocalization.string("Purchase is waiting for approval")
                        case .cancelled, .failed:
                            break
                        }
                    }
                }
                .padding(.top, 14)

                HStack(spacing: 18) {
                    Button("Restore") {
                        Task {
                            switch await purchases.restore() {
                            case .restored:
                                restoreMessage = AppLocalization.string("Drift Pro was restored.")
                            case .nothingToRestore:
                                restoreMessage = AppLocalization.string("No active Drift Pro purchase was found.")
                            case .failed(let message):
                                restoreMessage = message
                            }
                        }
                    }
                    Link("Privacy", destination: URL(string: "https://github.com/selfboot/pink_noise/blob/main/PRIVACY.md")!)
                    Link("Terms", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(minHeight: 44)
            }
            .padding(18)
            .padding(.bottom, 20)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .driftBackground()
        .accessibilityIdentifier("paywall.screen")
        .interactiveDismissDisabled(purchases.purchaseState == .purchasing)
        .task {
            if purchases.isConfigured, purchases.lifetimePackage == nil {
                await purchases.loadOfferings()
            }
        }
        .alert("Restore purchases", isPresented: Binding(
            get: { restoreMessage != nil },
            set: { if !$0 { restoreMessage = nil } }
        )) {
            Button("OK") { restoreMessage = nil }
        } message: {
            Text(restoreMessage ?? "")
        }
    }

    private var purchaseButtonTitle: String {
        if purchases.isPro { return AppLocalization.string("Drift Pro is unlocked") }
        if purchases.purchaseState == .pending { return AppLocalization.string("Purchase pending") }
        return AppLocalization.string("Unlock Drift Pro")
    }

    private func benefit(_ symbol: String, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(DriftTheme.pink)
                .frame(width: 38, height: 38)
                .background(DriftTheme.surface, in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}
