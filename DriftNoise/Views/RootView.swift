import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var purchases: PurchaseManager
    @Query(sort: \SceneRecord.updatedAt, order: .reverse) private var scenes: [SceneRecord]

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

            if model.hasCompletedOnboarding {
                AmbientPlaybackEffect(
                    kind: model.visualAmbient,
                    isPlaying: model.audio.isPlaying && scenePhase == .active
                )
            }

            if let toast = model.toastMessage {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.bottom, 118)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                .task(id: toast) {
                    try? await Task.sleep(for: .seconds(2))
                    withAnimation { model.toastMessage = nil }
                }
            }

            if let error = model.audio.lastError {
                VStack {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(DriftTheme.amber)
                        Text(error).font(.caption).lineLimit(2)
                        Spacer()
                        Button("Retry") { model.audio.play() }
                            .font(.caption.weight(.semibold))
                    }
                    .padding(12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    Spacer()
                }
            } else if let notice = model.audio.noticeMessage {
                VStack {
                    HStack(spacing: 10) {
                        Image(systemName: "headphones")
                        Text(notice).font(.caption)
                        Spacer()
                    }
                    .padding(12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    Spacer()
                }
                .task(id: notice) {
                    try? await Task.sleep(for: .seconds(4))
                    model.audio.clearNotice()
                }
            }
        }
        .sheet(isPresented: $model.showStudio) { StudioView() }
        .sheet(isPresented: $model.showTimer) { TimerView() }
        .sheet(isPresented: $model.showPaywall) { PaywallView() }
        .sheet(isPresented: $model.showSettings) { SettingsView() }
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
        .onChange(of: model.shortcutRequestGeneration) { _, _ in
            model.handlePendingShortcut(
                isPro: purchases.isPro,
                availableScenes: sceneSnapshots
            )
        }
        .onChange(of: purchases.isPro) { _, isPro in
            if isPro { model.completePendingPremiumAction() }
            refreshAccessDependentState()
        }
        .onChange(of: purchases.entitlementResolution) { _, _ in
            refreshAccessDependentState()
        }
        .onChange(of: purchases.purchaseState) { _, state in
            if !purchases.isPro,
               !model.showPaywall,
               state == .idle || state == .failed {
                model.cancelPendingPremiumAction()
            }
        }
        .onOpenURL { url in
            model.handleSystemControlURL(url, isPro: purchases.isPro)
        }
    }

    private var sceneSnapshots: [SoundSceneSnapshot] {
        scenes.map(\.snapshot)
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

private struct MainTabView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        ZStack(alignment: .bottom) {
            Group {
                switch model.selectedTab {
                case .listen: ListenView()
                case .sounds: SoundsView()
                case .saved: SavedView()
                case .settings: SettingsView(showsDoneButton: false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, 76)

            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 0) {
                    tabButton(.listen, title: AppLocalization.string("Listen"), symbol: "house")
                    tabButton(.sounds, title: AppLocalization.string("Sounds"), symbol: "waveform")
                    playbackButton
                    tabButton(.saved, title: AppLocalization.string("Saved"), symbol: "bookmark")
                    tabButton(.settings, title: AppLocalization.string("Settings"), symbol: "gearshape")
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 5)
                .background(DriftTheme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 24).stroke(DriftTheme.hairline))
            }
            .dynamicTypeSize(...DynamicTypeSize.large)
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 6)
            .background(DriftTheme.background)
        }
        .driftBackground()
    }

    private var playbackButton: some View {
        Button(action: model.togglePlayback) {
            Image(systemName: model.audio.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(DriftTheme.background)
                .frame(width: 50, height: 50)
                .background(Color.primary, in: Circle())
                .shadow(color: .black.opacity(0.2), radius: 10, y: 5)
            .frame(maxWidth: .infinity)
            .frame(height: 62)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(AppLocalization.string(model.audio.isPlaying ? "Pause" : "Play"))
        .accessibilityIdentifier("playback.toggle")
    }

    private func tabButton(_ tab: DriftTab, title: String, symbol: String) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.2)) { model.selectedTab = tab }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: model.selectedTab == tab ? .semibold : .regular))
                Text(title).font(.caption2)
            }
            .foregroundStyle(model.selectedTab == tab ? Color.primary : Color.secondary)
            .frame(maxWidth: .infinity)
            .frame(height: 62)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(model.selectedTab == tab ? .isSelected : [])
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
