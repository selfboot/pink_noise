import SwiftUI

struct SettingsView: View {
    var showsDoneButton = true
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var purchases: PurchaseManager
    @State private var restoreMessage: String?
    @State private var feedbackMail: FeedbackMailPayload?
    @State private var showsMailUnavailable = false

    var body: some View {
        @Bindable var model = model
        @Bindable var audio = model.audio

        NavigationStack {
            List {
                    Section {
                    Toggle(isOn: $audio.mixWithOtherAudio) {
                        settingsLabel("Mix with other audio", symbol: "waveform")
                    }
                    Toggle(isOn: $audio.pauseWhenHeadphonesDisconnect) {
                        settingsLabel("Pause instead of switching to speaker", symbol: "headphones")
                    }
                    Toggle(isOn: $audio.resumeAfterInterruptionEnabled) {
                        settingsLabel("Resume after interruption", symbol: "phone.arrow.up.right")
                    }
                    Toggle(isOn: $model.autoPlayOnLaunch) {
                        settingsLabel("Play automatically on launch", symbol: "play.circle")
                    }
                    HStack {
                        settingsLabel("Master volume", symbol: "speaker.wave.2")
                        Spacer()
                        Text("\(Int(audio.masterVolume * 100))%")
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $audio.masterVolume, in: 0.2...1)
                        .accessibilityLabel(AppLocalization.string("Master volume"))
                } header: {
                    Text(AppLocalization.string("Playback"))
                } footer: {
                    Text(AppLocalization.string(
                        "Keep Mix with Other Audio off for reliable Lock Screen and Control Center playback controls."
                    ))
                }

                Section {
                    Picker(selection: Binding(
                        get: { model.appLanguage },
                        set: { model.appLanguage = $0 }
                    )) {
                        ForEach(AppLanguage.allCases) { language in
                            Text(language.title).tag(language)
                        }
                    } label: {
                        settingsLabel("Language", symbol: "globe")
                    }
                    .accessibilityIdentifier("settings.language")
                    Picker(selection: Binding(
                        get: { model.appearance },
                        set: { model.appearance = $0 }
                    )) {
                        ForEach(AppAppearance.allCases) { appearance in
                            Text(appearance.title).tag(appearance)
                        }
                    } label: {
                        settingsLabel("Appearance", symbol: "circle.lefthalf.filled")
                    }
                    Toggle(isOn: $model.hapticsEnabled) {
                        settingsLabel("Haptics", symbol: "hand.tap")
                    }
                    Toggle(isOn: $model.volumeReminderEnabled) {
                        settingsLabel("Volume reminder", symbol: "ear.badge.checkmark")
                    }
                } header: { Text(AppLocalization.string("Experience")) }

                Section {
                    Button {
                        if purchases.isPro {
                            model.toastMessage = AppLocalization.string("Drift Pro is active")
                        } else {
                            dismiss()
                            model.showPaywall = true
                        }
                    } label: {
                        HStack {
                            settingsValueLabel(
                                purchases.isPro
                                    ? AppLocalization.string("Drift Pro unlocked")
                                    : AppLocalization.string("Unlock every color"),
                                symbol: "sparkles"
                            )
                            Spacer()
                            Text(purchases.isPro ? AppLocalization.string("Owned") : purchases.localizedPrice)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Button {
                        Task {
                            switch await purchases.restore() {
                            case .restored: restoreMessage = AppLocalization.string("Drift Pro was restored.")
                            case .nothingToRestore: restoreMessage = AppLocalization.string("No active purchase was found.")
                            case .failed(let message): restoreMessage = message
                            }
                        }
                    } label: {
                        HStack {
                            Spacer()
                            Label(AppLocalization.string("Restore purchases"), systemImage: "arrow.clockwise")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    .disabled(!purchases.isConfigured || purchases.isLoading)
                    .accessibilityIdentifier("settings.restore")
                } header: { Text(AppLocalization.string("Drift Pro")) }

                Section {
                    NavigationLink {
                        AudioLicensesView()
                    } label: {
                        settingsLabel("Audio licenses", symbol: "music.note.list")
                    }
                    SettingsDetailRow(
                        symbol: "lock",
                        title: "Privacy",
                        detail: "No account, ads, tracking, microphone access, or cloud sync. RevenueCat processes purchase history only for Pro access and purchase analytics.",
                        identifier: "settings.privacy"
                    )
                    SettingsDetailRow(
                        symbol: "ear",
                        title: "Listening safety",
                        detail: "Drift is not a medical product. Keep the volume comfortable and pause if you feel discomfort.",
                        identifier: "settings.safety"
                    )
                } header: { Text(AppLocalization.string("Audio & privacy")) }

                Section {
                    Link(destination: URL(string: "https://github.com/selfboot/pink_noise/blob/main/PRIVACY.md")!) {
                        settingsLabel("Privacy policy", symbol: "lock.doc")
                    }
                    Link(destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!) {
                        settingsLabel("Terms of use", symbol: "doc.text")
                    }
                    Button {
                        presentFeedback()
                    } label: {
                        settingsLabel("Feedback", symbol: "envelope")
                    }
                    .accessibilityIdentifier("settings.feedback")
                    HStack {
                        settingsLabel("Version", symbol: "info.circle")
                        Spacer()
                        Text(version).foregroundStyle(.secondary)
                    }
                } header: { Text(AppLocalization.string("About")) }

                Section {
                    SettingsDetailRow(
                        symbol: model.audio.playbackHealth.failureCount == 0
                            ? "checkmark.shield" : "exclamationmark.triangle",
                        title: "Playback status",
                        detail: playbackHealthDetail,
                        identifier: "settings.playbackHealth"
                    )
                    ShareLink(
                        item: DiagnosticsExport(contents: diagnosticsText),
                        preview: SharePreview("Drift Diagnostics")
                    ) {
                        settingsLabel("Export diagnostics", symbol: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("settings.exportDiagnostics")
                    Text(AppLocalization.string("Includes app, device, audio route and playback recovery details plus up to 200 local technical events. Scene names and other user text are never included."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("settings.diagnosticsDetail")
                } header: { Text(AppLocalization.string("Diagnostics")) }

                    Text(AppLocalization.string("Works offline · Nothing to sync"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
                .scrollContentBackground(.hidden)
                .listSectionSpacing(16)
                .driftBackground()
                .safeAreaInset(edge: .top, spacing: 0) {
                    if !showsDoneButton {
                        PageHeader(
                            title: AppLocalization.string("Settings"),
                            subtitle: AppLocalization.string("Playback, preferences, and support.")
                        )
                        .accessibilityIdentifier("pageHeader.settings")
                        .padding(.horizontal, 18)
                        // A List's safe-area inset already includes its 18-point
                        // content margin; keep the visible title baseline aligned
                        // with the ScrollView-based tabs.
                        .padding(.top, 10)
                        .padding(.bottom, 14)
                        .background(DriftTheme.background)
                    }
                }
                .alert(AppLocalization.string("Restore purchases"), isPresented: Binding(
                    get: { restoreMessage != nil },
                    set: { if !$0 { restoreMessage = nil } }
                )) {
                    Button(AppLocalization.string("OK")) { restoreMessage = nil }
                } message: {
                    Text(restoreMessage ?? "")
                }
                .alert(AppLocalization.string("Mail is not configured"), isPresented: $showsMailUnavailable) {
                    Button(AppLocalization.string("Open feedback page")) {
                        openURL(URL(string: "https://github.com/selfboot/pink_noise/issues")!)
                    }
                    Button(AppLocalization.string("Cancel"), role: .cancel) {}
                } message: {
                    Text(AppLocalization.string("Set up an account in Apple Mail to send feedback with diagnostics attached, or use the feedback page."))
                }
                .sheet(item: $feedbackMail) { payload in
                    FeedbackMailView(payload: payload) {
                        feedbackMail = nil
                    }
                        .ignoresSafeArea()
                }
            .navigationTitle(showsDoneButton ? AppLocalization.string("Settings") : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(showsDoneButton ? .visible : .hidden, for: .navigationBar)
            .toolbar {
                if showsDoneButton {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(AppLocalization.string("Done")) { dismiss() }
                    }
                }
            }
        }
        .environment(\.locale, model.appLanguage.locale)
        .id(model.appLanguage)
        .accessibilityIdentifier("settings.screen")
    }

    private var version: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    private var diagnosticsText: String {
        DiagnosticLog.shared.exportText(contextLines: model.audio.diagnosticContextLines)
    }

    private func presentFeedback() {
        let canSendMail = FeedbackMailView.canSendMail
        DiagnosticLog.shared.record("feedback.composer_requested mail_available=\(canSendMail)")
        guard canSendMail else {
            showsMailUnavailable = true
            return
        }
        feedbackMail = FeedbackMailPayload.make(
            diagnostics: diagnosticsText,
            version: version
        )
    }

    private var playbackHealthDetail: String {
        let health = model.audio.playbackHealth
        var parts = [health.lastEvent.title]
        parts.append(String(
            format: AppLocalization.string("%d automatic recoveries"),
            health.recoveryCount
        ))
        if health.failureCount > 0 {
            parts.append(String(
                format: AppLocalization.string("%d start failures"),
                health.failureCount
            ))
        }
        if let date = health.lastSuccessfulStart {
            parts.append(String(
                format: AppLocalization.string("Last started %@"),
                date.formatted(date: .abbreviated, time: .shortened)
            ))
        }
        return parts.joined(separator: " · ")
    }

    private func settingsLabel(_ title: String, symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DriftTheme.pink)
                .frame(width: 24, alignment: .center)
            Text(AppLocalization.string(title))
        }
    }

    private func settingsValueLabel(_ title: String, symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DriftTheme.pink)
                .frame(width: 24, alignment: .center)
            Text(title)
        }
    }
}

private struct SettingsDetailRow: View {
    let symbol: String
    let title: String
    let detail: String
    let identifier: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DriftTheme.pink)
                .frame(width: 24, height: 22, alignment: .center)
            VStack(alignment: .leading, spacing: 5) {
                Text(AppLocalization.string(title))
                    .font(.body)
                Text(AppLocalization.string(detail))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 3)
        .accessibilityIdentifier(identifier)
    }
}

private struct AudioLicensesView: View {
    var body: some View {
        List {
            Section {
                Text(AppLocalization.string("Noise colors are synthesized on your device. Nature and place sounds use bundled CC0 field recordings, so every sound remains available offline."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach(NoiseKind.allCases) { kind in
                    licenseRow(title: kind.displayName, detail: kind.subtitle)
                }
            } header: { Text(AppLocalization.string("Noise colors")) }

            Section {
                Text(AppLocalization.string("Green and grey noise do not have one universal industry curve. Drift uses a documented, simplified spectral shape for a natural midrange and perceptually even listening; these are sound-design choices, not medical standards."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: { Text(AppLocalization.string("Green & grey noise")) }

            Section {
                ForEach(AmbientKind.allCases) { kind in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(kind.name).font(.headline)
                        Text(kind.subtitle).font(.caption).foregroundStyle(.secondary)
                        Link(destination: kind.recordingSourceURL) {
                            Text(
                                String(
                                    format: AppLocalization.string("Source: %@ · License: CC0 1.0"),
                                    kind.recordingAttribution
                                )
                            )
                            .font(.caption2)
                        }
                    }
                    .padding(.vertical, 3)
                }
            } header: { Text(AppLocalization.string("Nature & places")) }
        }
        .navigationTitle(AppLocalization.string("Audio licenses"))
    }

    private func licenseRow(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.headline)
            Text(detail).font(.caption).foregroundStyle(.secondary)
            Text(AppLocalization.string("Source: Drift procedural generator · License: App-owned code"))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
    }
}
