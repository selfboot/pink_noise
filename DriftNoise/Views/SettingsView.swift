import SwiftUI

struct SettingsView: View {
    var showsDoneButton = true
    @Environment(AppModel.self) private var model
    @Environment(FeedbackDraft.self) private var feedbackDraft
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var purchases: PurchaseManager
    @State private var restoreResult: RestoreResult?
    @State private var showsFeedback = false

    var body: some View {
        NavigationStack {
            List {
                membershipSection
                playbackSection
                experienceSection
                aboutSection

                Text(AppLocalization.string("Works offline · Nothing to sync"))
                    .font(.caption2)
                    .foregroundStyle(DriftTheme.subtle)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            // With no navigation bar, keep scrolling rows out of the status bar.
            .clipped()
            .tint(colorScheme == .dark ? DriftTheme.violet : DriftTheme.accent)
            .driftSettingsList()
            .contentMargins(.top, showsDoneButton ? nil : DriftTheme.tabTopSpacing, for: .scrollContent)
            .driftNavigationTitle(showsDoneButton ? AppLocalization.string("Settings") : "")
            .toolbar(showsDoneButton ? .visible : .hidden, for: .navigationBar)
            .toolbar {
                if showsDoneButton {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(AppLocalization.string("Done")) { dismiss() }
                    }
                }
            }
            .alert(AppLocalization.string("Restore purchases"), isPresented: Binding(
                get: { restoreResult != nil },
                set: { if !$0 { restoreResult = nil } }
            )) {
                Button(AppLocalization.string("OK")) { restoreResult = nil }
            } message: {
                Text(restoreResult?.message ?? "")
            }
            .sheet(isPresented: $showsFeedback) {
                NavigationStack { FeedbackView() }
                    .presentationDetents([.large])
            }
        }
        .environment(\.locale, model.appLanguage.locale)
        .id(model.appLanguage)
        .accessibilityIdentifier("settings.screen")
    }

    private var membershipSection: some View {
        Section {
            Group {
                if purchases.isPro {
                    membershipRow
                } else {
                    Button {
                        if showsDoneButton { dismiss() }
                        model.showPaywall = true
                    } label: {
                        membershipRow
                    }
                    .buttonStyle(.plain)
                }
            }
            .accessibilityIdentifier("settings.membership")

            Button {
                Task { restoreResult = await purchases.restore() }
            } label: {
                HStack(spacing: 12) {
                    SettingsRowLabel("Restore purchases", symbol: "arrow.clockwise")
                    Spacer(minLength: 8)
                    if purchases.isRestoring {
                        ProgressView().tint(.primary)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(!purchases.isConfigured || purchases.isLoading)
            .accessibilityIdentifier("settings.restore")
        }
        .driftSettingsSection()
    }

    private var membershipRow: some View {
        HStack(spacing: 12) {
            SettingsRowLabel(
                "Drift Pro",
                symbol: purchases.isPro ? "checkmark.seal.fill" : "sparkles",
                detail: purchases.isPro ? nil : "One-time purchase · No subscription"
            )
            Spacer(minLength: 8)
            if purchases.isPro {
                Text(AppLocalization.string("Owned"))
                    .font(.subheadline)
                    .foregroundStyle(DriftTheme.accent)
            } else {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DriftTheme.subtle)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 4)
    }

    private var playbackSection: some View {
        @Bindable var model = model
        @Bindable var audio = model.audio

        return Section {
            Toggle(isOn: $audio.mixWithOtherAudio) {
                SettingsRowLabel("Mix with other audio", symbol: "waveform",
                                 detail: "Turn off for reliable playback controls on the Lock Screen and in Control Center.")
            }
            .accessibilityIdentifier("settings.mixWithOtherAudio")
            Toggle(isOn: $audio.pauseWhenHeadphonesDisconnect) {
                SettingsRowLabel("Pause instead of switching to speaker", symbol: "headphones")
            }
            Toggle(isOn: $audio.resumeAfterInterruptionEnabled) {
                SettingsRowLabel("Resume after interruption", symbol: "phone.arrow.up.right")
            }
            Toggle(isOn: $model.autoPlayOnLaunch) {
                SettingsRowLabel("Play automatically on launch", symbol: "play.circle")
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SettingsRowLabel("Master volume", symbol: "speaker.wave.2")
                    Spacer(minLength: 8)
                    Text(audio.masterVolume, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                        .foregroundStyle(DriftTheme.subtle)
                }
                Slider(value: $audio.masterVolume, in: SoundSceneSafety.masterVolumeRange)
                    .tint(DriftTheme.accent)
                    .driftSliderTrack()
                    .accessibilityLabel(AppLocalization.string("Master volume"))
            }
            .padding(.vertical, 4)
        } header: {
            Text(AppLocalization.string("Playback"))
        }
        .driftSettingsSection()
    }

    private var experienceSection: some View {
        @Bindable var model = model

        return Section {
            SettingsPickerRow("Language", symbol: "globe", selection: $model.appLanguage,
                              selectedTitle: model.appLanguage.title) {
                ForEach(AppLanguage.allCases) { language in
                    Text(verbatim: language.menuTitle)
                        .accessibilityLabel(language.title)
                        .tag(language)
                }
            }
            .accessibilityIdentifier("settings.language")

            SettingsPickerRow("Appearance", symbol: "circle.lefthalf.filled", selection: $model.appearance,
                              selectedTitle: model.appearance.title) {
                ForEach(AppAppearance.allCases) { appearance in
                    Text(appearance.title).tag(appearance)
                }
            }
            .accessibilityIdentifier("settings.appearance")

            Toggle(isOn: $model.hapticsEnabled) {
                SettingsRowLabel("Haptics", symbol: "hand.tap")
            }
            Toggle(isOn: $model.volumeReminderEnabled) {
                SettingsRowLabel("Volume reminder", symbol: "ear.badge.checkmark")
            }
        } header: {
            Text(AppLocalization.string("Experience"))
        }
        .driftSettingsSection()
    }

    private var aboutSection: some View {
        Section {
            Button { showsFeedback = true } label: {
                SettingsActionLabel("Feedback", symbol: "envelope",
                                    detail: feedbackDraft.hasContent ? "Draft" : nil)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.feedback")

            Link(destination: DriftAppLinks.review) {
                SettingsActionLabel("Rate this app", symbol: "star")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.rateApp")

            NavigationLink {
                AudioCreditsView()
            } label: {
                SettingsRowLabel("Audio licenses", symbol: "waveform.badge.magnifyingglass")
            }
            .accessibilityIdentifier("settings.audioCredits")

            Link(destination: URL(string: "https://github.com/selfboot/pink_noise/blob/main/PRIVACY.md")!) {
                SettingsActionLabel("Privacy policy", symbol: "lock.doc")
            }
            .buttonStyle(.plain)

            Link(destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!) {
                SettingsActionLabel("Terms of use", symbol: "doc.text")
            }
            .buttonStyle(.plain)

            HStack(spacing: 12) {
                SettingsRowLabel("Version", symbol: "info.circle")
                Spacer(minLength: 8)
                Text(FeedbackSystemInfo.current.appVersion)
                    .foregroundStyle(DriftTheme.subtle)
            }
        } header: {
            Text(AppLocalization.string("About"))
        }
        .driftSettingsSection()
    }
}

private struct AudioCreditsView: View {
    var body: some View {
        List {
            Text(AppLocalization.string("Offline sound design"))
                .font(.subheadline)
                .foregroundStyle(DriftTheme.subtle)
                .listRowBackground(Color.clear)
            Section {
                ForEach(AmbientKind.allCases) { kind in
                    Link(destination: kind.recordingSourceURL) {
                        HStack(spacing: 12) {
                            Image(systemName: kind.symbol)
                                .foregroundStyle(DriftTheme.accent)
                                .frame(width: 24)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(kind.name)
                                Text(kind.recordingAttribution)
                                    .font(.caption)
                                    .foregroundStyle(DriftTheme.subtle)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.caption)
                                .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("credits.\(kind.rawValue)")
                    .buttonStyle(.plain)
                }
            } header: {
                Text(AppLocalization.string("Field recordings · CC0 1.0"))
            }
            .driftSettingsSection()
        }
        .driftSettingsList()
        .driftNavigationTitle(AppLocalization.string("Audio licenses"))
        .toolbar(.visible, for: .navigationBar)
    }
}

struct SettingsPickerRow<Selection: Hashable, Options: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let title: String
    let symbol: String
    @Binding var selection: Selection
    let selectedTitle: String
    @ViewBuilder let options: () -> Options

    init(_ title: String, symbol: String, selection: Binding<Selection>, selectedTitle: String,
         @ViewBuilder options: @escaping () -> Options) {
        self.title = title
        self.symbol = symbol
        self._selection = selection
        self.selectedTitle = selectedTitle
        self.options = options
    }

    var body: some View {
        Menu {
            Picker(AppLocalization.string(title), selection: $selection, content: options)
                .labelsHidden()
        } label: {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    SettingsRowLabel(title, symbol: symbol)
                    selectionLabel.padding(.leading, 36)
                }
            } else {
                HStack(spacing: 12) {
                    SettingsRowLabel(title, symbol: symbol)
                    Spacer(minLength: 8)
                    selectionLabel
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(AppLocalization.string(title))
        .accessibilityValue(selectedTitle)
    }

    private var selectionLabel: some View {
        HStack(spacing: 8) {
            Text(selectedTitle)
                .foregroundStyle(DriftTheme.subtle)
                .fixedSize(horizontal: false, vertical: true)
            if dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(DriftTheme.subtle)
                .accessibilityHidden(true)
        }
    }
}

struct SettingsRowLabel: View {
    let title: String
    let symbol: String
    var detail: String?

    init(_ title: String, symbol: String, detail: String? = nil) {
        self.title = title
        self.symbol = symbol
        self.detail = detail
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(DriftTheme.accent)
                .frame(width: 24, alignment: .center)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(AppLocalization.string(title))
                    .font(.body)
                    .foregroundStyle(.primary)
                if let detail {
                    Text(AppLocalization.string(detail))
                        .font(.caption)
                        .foregroundStyle(DriftTheme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

struct SettingsActionLabel: View {
    let title: String
    let symbol: String
    let detail: String?

    init(_ title: String, symbol: String, detail: String? = nil) {
        self.title = title
        self.symbol = symbol
        self.detail = detail
    }

    var body: some View {
        HStack(spacing: 12) {
            SettingsRowLabel(title, symbol: symbol, detail: detail)
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(DriftTheme.subtle)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }
}
