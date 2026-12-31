import SwiftData
import SwiftUI
import StoreKit

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    @EnvironmentObject private var purchases: PurchaseManager
    @Query(sort: \SceneRecord.updatedAt, order: .reverse) private var scenes: [SceneRecord]
    @State private var paywallWasPresented = false
    @State private var dismissedPaywallAwaitingStoreResult = false
    @State private var feedbackDraft = FeedbackDraft()

    var body: some View {
        @Bindable var model = model

        ZStack {
            if model.hasCompletedOnboarding {
                MainTabView()
                    .id(model.appLanguage)
            } else {
                OnboardingView()
                    .transition(.opacity)
            }

            if model.hasCompletedOnboarding && model.selectedTab != .listen {
                AmbientPlaybackEffect(
                    kind: model.visualAmbient,
                    isPlaying: model.audio.isPlaying && scenePhase == .active
                )
            }

            if let error = model.audio.lastError {
                VStack {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(DriftTheme.amber)
                        Text(error).font(.caption).lineLimit(2)
                        Spacer()
                        Button("Retry") { model.togglePlayback() }
                            .disabled(!model.canTogglePlayback || model.audio.isPlaying)
                            .font(.caption.weight(.semibold))
                    }
                    .padding(12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    Spacer()
                }
            } else if let notice = model.audio.noticeMessage {
                banner(notice, symbol: "headphones")
                    .task(id: notice) {
                        guard await TransientMessageLifetime.waitForDismissal(after: .seconds(4)),
                              model.audio.noticeMessage == notice else { return }
                        model.audio.clearNotice()
                    }
            } else if let toast = model.toastMessage,
                      !model.showStudio, !model.showTimer, !model.showPaywall, !model.showSettings {
                banner(toast)
                    .task(id: toast) {
                        guard await TransientMessageLifetime.waitForDismissal(after: .seconds(2)),
                              model.toastMessage == toast else { return }
                        withAnimation { model.toastMessage = nil }
                    }
            }
        }
        .sheet(isPresented: $model.showStudio, onDismiss: editorSheetDidDismiss) { StudioView() }
        .sheet(isPresented: $model.showTimer, onDismiss: editorSheetDidDismiss) { TimerView() }
        .sheet(isPresented: $model.showPaywall, onDismiss: paywallDidDismiss) {
            PaywallView()
                .onAppear {
                    paywallWasPresented = true
                    dismissedPaywallAwaitingStoreResult = false
                }
        }
        .sheet(isPresented: $model.showSettings) { SettingsView() }
        .environment(feedbackDraft)
        .environment(\.locale, model.appLanguage.locale)
        .preferredColorScheme(model.appearance.colorScheme)
        .animation(.easeInOut(duration: 0.25), value: model.hasCompletedOnboarding)
        .task {
            seedUITestScenesIfRequested()
            refreshAccessDependentState()
            model.handlePendingShortcut(
                isPro: purchases.isPro,
                availableScenes: sceneSnapshots
            )
        }
        .onChange(of: sceneSnapshots) { _, snapshots in
            refreshAccessDependentState(snapshots: snapshots)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.flushPendingMixPersistence() }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            guard !Task.isCancelled, scenePhase == .active else { return }
            model.finishLaunchPlayback()
            do { try await Task.sleep(for: .milliseconds(1700)) } catch { return }
            guard !Task.isCancelled, scenePhase == .active else { return }
            requestReviewIfAppropriate()
        }
        .onChange(of: model.shortcutRequestGeneration) { _, _ in
            model.handlePendingShortcut(
                isPro: purchases.isPro,
                availableScenes: sceneSnapshots
            )
        }
        .onChange(of: purchases.isPro) { _, isPro in
            if isPro {
                model.completePendingPremiumAction()
                model.showPaywall = false
                dismissedPaywallAwaitingStoreResult = false
            }
            refreshAccessDependentState()
        }
        .onChange(of: purchases.entitlementResolution) { _, _ in
            refreshAccessDependentState()
        }
        .onChange(of: purchases.purchaseState) { _, state in
            if dismissedPaywallAwaitingStoreResult,
               !purchases.isPro,
               !model.showPaywall,
               state == .idle || state == .failed {
                model.cancelPendingPremiumAction()
                dismissedPaywallAwaitingStoreResult = false
            }
        }
        .onOpenURL { url in
            model.handleSystemControlURL(url, isPro: purchases.isPro)
        }
    }

    private func banner(_ message: String, symbol: String? = nil) -> some View {
        HStack(spacing: 10) {
            if let symbol {
                Image(systemName: symbol).foregroundStyle(DriftTheme.accent).accessibilityHidden(true)
            }
            Text(message)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.center)
                .lineLimit(3)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .driftPanel(radius: 18)
        .frame(maxWidth: 540)
        .padding(.horizontal, 18)
        .padding(.top, model.selectedTab == .listen ? 58 : 8)
        .frame(maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    private var sceneSnapshots: [SoundSceneSnapshot] {
        scenes.map(\.snapshot)
    }

    private func requestReviewIfAppropriate() {
        let canPresent = model.hasCompletedOnboarding
            && model.selectedTab == .listen
            && !model.audio.isPlaying && !model.sleepTimer.isActive
            && model.previewingSource == nil
            && model.audio.lastError == nil && model.audio.noticeMessage == nil
            && model.toastMessage == nil
            && !model.showStudio && !model.showTimer
            && !model.showPaywall && !model.showSettings
            && !purchases.hasPendingStoreResult
            && !ProcessInfo.processInfo.arguments.contains("-driftDisableReviewPrompts")
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        if model.reviewPrompts.prepareRequest(version: version, canPresent: canPresent) {
            requestReview()
        }
    }

    private func editorSheetDidDismiss() {
        model.editorSheetDidDismiss(isPro: purchases.isPro)
    }

    private func paywallDidDismiss() {
        // An earlier sheet's completion must not reset a newer presentation.
        guard !model.showPaywall else { return }
        let shouldCancel = PaywallDismissalPolicy.shouldCancelPendingAction(
            wasPresented: paywallWasPresented,
            isPresented: model.showPaywall,
            isPro: purchases.isPro,
            hasPendingStoreResult: purchases.hasPendingStoreResult
        )
        dismissedPaywallAwaitingStoreResult = paywallWasPresented
            && !model.showPaywall && !purchases.isPro && purchases.hasPendingStoreResult
        paywallWasPresented = false
        if shouldCancel { model.cancelPendingPremiumAction() }
    }

    private func refreshAccessDependentState(
        snapshots: [SoundSceneSnapshot]? = nil
    ) {
        let allSnapshots = snapshots ?? sceneSnapshots
        let navigable = purchases.isPro
            ? allSnapshots
            : allSnapshots.filter { !$0.requiresPro }
        model.updateRemoteScenes(navigable)
        model.enforceFreeAccessIfNeeded(
            isEntitlementResolved: purchases.entitlementResolution == .resolved,
            isPro: purchases.isPro
        )
    }

    private func seedUITestScenesIfRequested() {
        if ProcessInfo.processInfo.arguments.contains("-driftSeedDuplicateAmbientScene") {
            scenes.forEach(context.delete)
            context.insert(SceneRecord(
                name: "UI Test Duplicate Rain",
                layers: [
                    SoundLayer(source: .ambient(.rain), volume: 0.32),
                    SoundLayer(source: .ambient(.rain), volume: 0.24)
                ]
            ))
            try? context.save()
            return
        }
        guard ProcessInfo.processInfo.arguments.contains("-driftSeedSavedScenes") else { return }
        scenes.forEach(context.delete)
        context.insert(SceneRecord(
            name: "UI Test Rain",
            layers: [SoundLayer(source: .ambient(.rain), volume: 0.45)]
        ))
        context.insert(SceneRecord(
            name: "UI Test Pink",
            layers: [SoundLayer(source: .noise(.pink), volume: 0.68)]
        ))
        try? context.save()
    }
}

enum PaywallDismissalPolicy {
    static func shouldCancelPendingAction(
        wasPresented: Bool,
        isPresented: Bool,
        isPro: Bool,
        hasPendingStoreResult: Bool
    ) -> Bool {
        // A temporary false binding while another sheet closes is not a
        // dismissal unless the paywall actually appeared.
        wasPresented && !isPresented && !isPro && !hasPendingStoreResult
    }
}

enum TransientMessageLifetime {
    static func waitForDismissal(after delay: Duration) async -> Bool {
        do {
            try await Task.sleep(for: delay)
            return !Task.isCancelled
        } catch {
            return false
        }
    }
}

private struct MainTabView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch model.selectedTab {
                case .listen: ListenView()
                case .sounds: SoundsView()
                case .saved: SavedView()
                case .settings: SettingsView(showsDoneButton: false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if model.selectedTab != .listen {
                MiniPlayer()
                    .frame(maxWidth: 620)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 7)
            }
            if model.selectedTab == .listen { Divider() }
            HStack(spacing: 0) {
                tabButton(.listen, title: AppLocalization.string("Listen"), symbol: "headphones")
                tabButton(.sounds, title: AppLocalization.string("Sounds"), symbol: "waveform")
                tabButton(.saved, title: AppLocalization.string("Saved"), symbol: "heart")
                tabButton(.settings, title: AppLocalization.string("Settings"), symbol: "gearshape")
            }
            .frame(maxWidth: 680)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .padding(.horizontal, 12)
            .padding(.top, 5)
            .padding(.bottom, 3)
        }
        .driftBackground()
    }

    private func tabButton(_ tab: DriftTab, title: String, symbol: String) -> some View {
        let selected = model.selectedTab == tab
        return Button {
            model.selectedTab = tab
        } label: {
            VStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 21, weight: selected ? .semibold : .regular))
                    .frame(height: 24)
                Text(title)
                    .font(.caption2.weight(selected ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(selected ? DriftTheme.accent : DriftTheme.subtle)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(tabIdentifier(tab))
    }

    private func tabIdentifier(_ tab: DriftTab) -> String {
        switch tab {
        case .listen: "tab.listen"
        case .sounds: "tab.sounds"
        case .saved: "tab.saved"
        case .settings: "tab.settings"
        }
    }
}
