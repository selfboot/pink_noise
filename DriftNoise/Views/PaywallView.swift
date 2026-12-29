import SwiftUI

struct PaywallView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var purchases: PurchaseManager
    @State private var restoreResult: RestoreResult?
    @State private var canRetryPendingPurchase = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                HStack {
                    RoundIconButton(symbol: "xmark", label: AppLocalization.string("Close")) {
                        dismiss()
                    }
                    .disabled(purchases.storeOperation != nil)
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

                if let error = purchases.errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(.top, 12)
                } else if purchases.purchaseState == .pending {
                    Label("Purchase pending approval", systemImage: "clock")
                        .font(.caption)
                        .foregroundStyle(DriftTheme.amber)
                        .padding(.top, 12)
                } else if canRetryPendingPurchase {
                    Text("Pro is not active yet. If approval is still pending, wait before trying again.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, 12)
                }

                if purchases.isConfigured, purchases.lifetimePackage == nil, !purchases.isPro {
                    if purchases.isLoadingOfferings {
                        ProgressView(AppLocalization.string("Loading price…"))
                            .font(.caption)
                            .padding(.top, 12)
                    } else {
                        Button("Retry loading purchase options") {
                            Task {
                                await purchases.loadOfferings()
                                await purchases.refreshStatus()
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(purchases.storeOperation != nil)
                        .padding(.top, 12)
                        .accessibilityIdentifier("paywall.retryOfferings")
                    }
                }

                DriftPrimaryButton(
                    title: purchaseButtonTitle,
                    isLoading: purchases.isPurchasing,
                    disabled: purchases.isPro
                        || purchases.isLoading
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

                if purchases.purchaseState == .pending {
                    Button {
                        Task {
                            await purchases.refreshStatus(recheckPending: true)
                            if purchases.isPro { dismiss() }
                        }
                    } label: {
                        HStack {
                            if purchases.statusRefreshInProgress { ProgressView() }
                            Text("Check purchase status")
                        }
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 44)
                    }
                    .disabled(purchases.statusRefreshInProgress || purchases.storeOperation != nil)
                    .accessibilityIdentifier("paywall.checkPurchaseStatus")
                }

                HStack(spacing: 18) {
                    Button {
                        Task { restoreResult = await purchases.restore() }
                    } label: {
                        if purchases.isRestoring {
                            ProgressView()
                        } else {
                            Text("Restore")
                        }
                    }
                    .accessibilityLabel(AppLocalization.string("Restore purchases"))
                    .disabled(!purchases.isConfigured || purchases.isLoading)
                    .accessibilityIdentifier("paywall.restore")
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
        .interactiveDismissDisabled(purchases.storeOperation != nil)
        .onChange(of: purchases.purchaseState) { previous, current in
            canRetryPendingPurchase = previous == .pending && current == .idle
        }
        .task {
            if purchases.isConfigured, purchases.lifetimePackage == nil {
                await purchases.loadOfferings()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, purchases.isConfigured, purchases.lifetimePackage == nil {
                Task { await purchases.loadOfferings() }
            }
        }
        .alert("Restore purchases", isPresented: Binding(
            get: { restoreResult != nil },
            set: { if !$0 { restoreResult = nil } }
        )) {
            Button("OK") { restoreResult = nil }
        } message: {
            Text(restoreResult?.message ?? "")
        }
    }

    private var purchaseButtonTitle: String {
        if purchases.isPro { return AppLocalization.string("Drift Pro is unlocked") }
        if purchases.purchaseState == .pending { return AppLocalization.string("Purchase pending") }
        if canRetryPendingPurchase { return AppLocalization.string("Retry purchase") }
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
