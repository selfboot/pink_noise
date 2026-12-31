import SwiftUI

struct PaywallView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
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
                        .foregroundStyle(DriftTheme.accent)
                    Spacer()
                    Color.clear.frame(width: 44, height: 44)
                }

                introduction

                VStack(spacing: 12) {
                    benefit("water.waves", title: AppLocalization.string("Nature & places"),
                            detail: String(format: AppLocalization.string("%d more sounds, including thunder and ocean waves"),
                                           AmbientKind.allCases.filter(\.isPro).count))
                    benefit("waveform.path", title: AppLocalization.string("All noise colors"), detail: AppLocalization.string("Green, Grey, Blue and future generators"))
                    benefit("slider.horizontal.3", title: AppLocalization.string("Three-layer Studio"), detail: AppLocalization.string("Shape tone, warmth and stereo width"))
                    benefit("bookmark", title: AppLocalization.string("Unlimited scenes"), detail: AppLocalization.string("Save a quiet place for every moment"))
                    benefit("command", title: AppLocalization.string("Shortcuts"), detail: AppLocalization.string("Start a scene with Siri or the Shortcuts app"))
                }
                .padding(.vertical, 20)

                let priceLayout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(spacing: 10))
                priceLayout {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Drift Pro").font(.headline)
                        Text("One-time purchase · No subscription")
                            .font(.caption).foregroundStyle(DriftTheme.subtle)
                    }
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    HStack(spacing: 8) {
                        if purchases.isLoadingOfferings && purchases.lifetimePackage == nil {
                            ProgressView().tint(DriftTheme.accent)
                        }
                        Text(purchases.localizedPrice)
                            .font(purchases.lifetimePackage == nil ? .subheadline.weight(.medium) : .title3.bold())
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(15)
                .driftPanel(radius: 18)

                if let error = purchases.errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(DriftTheme.errorLabel)
                        .multilineTextAlignment(.center)
                        .padding(.top, 12)
                } else if purchases.purchaseState == .pending {
                    Label("Purchase pending approval", systemImage: "clock")
                        .font(.caption)
                        .foregroundStyle(DriftTheme.symbolColor(DriftTheme.amber))
                        .padding(.top, 12)
                } else if canRetryPendingPurchase {
                    Text("Pro is not active yet. If approval is still pending, wait before trying again.")
                        .font(.caption)
                        .foregroundStyle(DriftTheme.subtle)
                        .multilineTextAlignment(.center)
                        .padding(.top, 12)
                }

                purchaseAction
                    .padding(.top, 14)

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
                .foregroundStyle(DriftTheme.subtle)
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

    private var requestedSound: SoundSource? {
        // The preview stops before the paywall appears. Its selection remains
        // on the pending action until the purchase succeeds or is dismissed.
        switch model.pendingPremiumAction {
        case .selectNoise(let kind): return .noise(kind)
        case .selectAmbient(let kind): return .ambient(kind)
        case .selectLibrarySource(let source), .addLayer(let source), .addFirstLayer(let source, _, _),
             .replaceLayer(_, let source):
            return source.isPro ? source : nil
        default: return nil
        }
    }

    private var introduction: some View {
        let sound = requestedSound
        return VStack(spacing: 10) {
            if let sound {
                SoundThumbnail(source: sound, size: 76)
                    .accessibilityHidden(true)
            } else {
                FrequencyOrb(isPlaying: true, size: 88)
            }
            Text(sound.map { String(format: AppLocalization.string("Unlock %@"), $0.title) }
                 ?? AppLocalization.string("Keep it simple.\nKeep it yours."))
                .font(.system(.title, design: .rounded, weight: .bold))
                .accessibilityIdentifier("paywall.headline")
            Text(sound == nil
                ? AppLocalization.string("More control, still private. Pay once and keep every Pro feature.")
                : String(format: AppLocalization.string("Listen to all %d sounds with a single purchase."),
                         NoiseKind.allCases.count + AmbientKind.allCases.count))
                .font(.subheadline)
                .foregroundStyle(DriftTheme.subtle)
        }
        .multilineTextAlignment(.center)
        .padding(.top, 6)
    }

    @ViewBuilder private var purchaseAction: some View {
        if purchases.purchaseState == .pending {
            DriftPrimaryButton(title: AppLocalization.string("Check purchase status"),
                               isLoading: purchases.statusRefreshInProgress,
                               disabled: purchases.storeOperation != nil) {
                Task {
                    await purchases.refreshStatus(recheckPending: true)
                    if purchases.isPro { dismiss() }
                }
            }
            .accessibilityIdentifier("paywall.checkPurchaseStatus")
        } else if purchases.lifetimePackage == nil && !purchases.isPro {
            if purchases.isConfigured && !purchases.isLoadingOfferings {
                DriftPrimaryButton(title: AppLocalization.string("Retry loading purchase options"),
                                   disabled: purchases.storeOperation != nil) {
                    Task {
                        await purchases.loadOfferings()
                        await purchases.refreshStatus()
                    }
                }
                .accessibilityIdentifier("paywall.retryOfferings")
            }
        } else {
            DriftPrimaryButton(title: purchaseButtonTitle,
                               isLoading: purchases.isPurchasing,
                               disabled: purchases.isPro || purchases.isLoading || !purchases.isConfigured) {
                Task {
                    switch await purchases.purchaseLifetime() {
                    case .purchased:
                        model.completePendingPremiumAction()
                        model.toastMessage = AppLocalization.string("Drift Pro unlocked")
                        dismiss()
                    case .pending:
                        model.toastMessage = AppLocalization.string("Purchase is waiting for approval")
                    case .cancelled, .failed: break
                    }
                }
            }
            .accessibilityIdentifier("paywall.purchase")
        }
    }

    private var purchaseButtonTitle: String {
        if purchases.isPro { return AppLocalization.string("Drift Pro is unlocked") }
        if canRetryPendingPurchase { return AppLocalization.string("Retry purchase") }
        return AppLocalization.string("Unlock Drift Pro")
    }

    private func benefit(_ symbol: String, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(DriftTheme.symbolColor(DriftTheme.pink))
                .frame(width: 38, height: 38)
                .background(DriftTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(DriftTheme.subtle)
            }
            Spacer()
        }
    }
}
