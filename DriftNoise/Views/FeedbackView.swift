import PhotosUI
import SwiftUI

/// Kept by the app's root view for this session only. Selected photos are
/// decoded on demand so a closed sheet doesn't retain full-size bitmaps.
@Observable
final class FeedbackDraft {
    var kind: FeedbackKind = .general
    var summary = ""
    var details = ""
    var selectedImages: [PhotosPickerItem] = []

    var hasContent: Bool {
        kind != .general || !summary.isEmpty || !details.isEmpty || !selectedImages.isEmpty
    }

    var hasSummary: Bool {
        !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func clear() {
        kind = .general
        summary = ""
        details = ""
        selectedImages = []
    }
}

struct FeedbackView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(FeedbackDraft.self) private var draft
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var screenshots: [FeedbackScreenshot] = []
    @State private var loadedSelection: [PhotosPickerItem] = []
    @State private var confirmDiscard = false
    @State private var showsSystemInfo = false
    @State private var mail: FeedbackMailPayload?
    @State private var mailResult: FeedbackMailResult?
    @State private var showsMailFallback = false
    @State private var notice: FeedbackNotice?
    @FocusState private var focusedField: Field?
    private let systemInfo = FeedbackSystemInfo.current

    private enum Field: Hashable { case summary, details }

    var body: some View {
        @Bindable var draft = draft
        return List {
            Section {
                SettingsPickerRow("Feedback type", symbol: draft.kind.symbol,
                                  selection: $draft.kind, selectedTitle: draft.kind.title) {
                    ForEach(FeedbackKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .accessibilityIdentifier("feedback.type")

                VStack(alignment: .leading, spacing: 6) {
                    let label = AppLocalization.string("Brief summary (required)")
                    TextField(label, text: $draft.summary, prompt: Text(label).foregroundColor(DriftTheme.subtle))
                        .textInputAutocapitalization(.sentences)
                        .submitLabel(.next)
                        .onSubmit { focusedField = .details }
                        .focused($focusedField, equals: .summary)
                        .accessibilityIdentifier("feedback.summary")
                    if !draft.hasSummary && draft.hasContent {
                        Text(AppLocalization.string("Add a summary to send your feedback."))
                            .font(.caption)
                            .foregroundStyle(DriftTheme.accent)
                    }
                }
            }
            .driftSettingsSection()

            Section {
                TextField(AppLocalization.string("Details (optional)"), text: $draft.details,
                          prompt: Text(AppLocalization.string("Please describe your feedback in detail…"))
                            .foregroundColor(DriftTheme.subtle), axis: .vertical)
                    .lineLimit(typeSize.isAccessibilitySize ? 3...8 : 4...12)
                    .focused($focusedField, equals: .details)
                    .accessibilityIdentifier("feedback.details")
            } header: {
                Text(AppLocalization.string("Details (optional)"))
            } footer: {
                Text(AppLocalization.string("Please include any steps that help us understand your feedback."))
                    .foregroundStyle(DriftTheme.subtle)
            }
            .driftSettingsSection()

            screenshotSection
            systemInfoSection
        }
        .driftSettingsList()
        .driftNavigationTitle(AppLocalization.string("Feedback"))
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("feedback.screen")
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button(action: prepareFeedback) {
                Label(AppLocalization.string("Send feedback"), systemImage: "paperplane.fill")
            }
            .buttonStyle(DriftPrimaryButtonStyle())
            .disabled(!canSend)
            .accessibilityIdentifier("feedback.send")
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .background(DriftTheme.background)
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(AppLocalization.string("Close")) { dismiss() }
                    .tint(.primary)
                    .accessibilityIdentifier("feedback.close")
            }
            if focusedField != nil {
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppLocalization.string("Done")) { focusedField = nil }
                        .accessibilityIdentifier("feedback.keyboardDone")
                }
            } else if draft.hasContent {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        focusedField = nil
                        confirmDiscard = true
                    } label: {
                        Label(AppLocalization.string("Discard draft"), systemImage: "trash")
                    }
                    .accessibilityIdentifier("feedback.discard")
                    .confirmationDialog(AppLocalization.string("Discard this draft?"),
                                        isPresented: $confirmDiscard, titleVisibility: .visible) {
                        Button(AppLocalization.string("Discard draft"), role: .destructive) {
                            draft.clear()
                        }
                        Button(AppLocalization.string("Cancel"), role: .cancel) {}
                    }
                }
            }
        }
        .task(id: draft.selectedImages) { await loadScreenshots() }
        .sheet(item: $mail, onDismiss: handleMailDismissed) { payload in
            FeedbackMailView(payload: payload) { result in
                mailResult = result
                mail = nil
            }
            .ignoresSafeArea()
        }
        .confirmationDialog(AppLocalization.string("Choose how to send feedback"),
                            isPresented: $showsMailFallback, titleVisibility: .visible) {
            Button(AppLocalization.string("Open in email app")) {
                guard let url = payload.mailtoURL else { notice = .mailUnavailable; return }
                openURL(url) { accepted in
                    if !accepted { notice = .mailUnavailable }
                }
            }
            Button(AppLocalization.string("Copy feedback")) {
                UIPasteboard.general.string = payload.copyText
                notice = .copied
            }
            Button(AppLocalization.string("Cancel"), role: .cancel) {}
        } message: {
            Text(String(format: AppLocalization.string(
                "Mail is not configured. Open another email app or copy your feedback and send it to %@. Add any screenshots manually in your email app."
            ), FeedbackMailPayload.email))
        }
        .alert(notice?.title ?? "", isPresented: Binding(
            get: { notice != nil },
            set: { if !$0 { notice = nil } }
        ), presenting: notice) { presentedNotice in
            Button(AppLocalization.string("OK")) {
                notice = nil
                if presentedNotice == .sent { dismiss() }
            }
        } message: { presentedNotice in
            Text(presentedNotice.message)
        }
        .tint(DriftTheme.accent)
    }

    private var screenshotSection: some View {
        @Bindable var draft = draft
        return Section {
            PhotosPicker(selection: $draft.selectedImages, maxSelectionCount: 5, matching: .images) {
                HStack(spacing: 12) {
                    SettingsRowLabel("Add screenshots", symbol: "photo.badge.plus")
                    Spacer(minLength: 8)
                    if isLoadingImages {
                        ProgressView().tint(.primary)
                    } else {
                        Text("\(screenshots.count)/5")
                            .font(.subheadline)
                            .foregroundStyle(DriftTheme.subtle)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("feedback.screenshots")

            if !screenshots.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(screenshots) { screenshot in
                            Image(uiImage: screenshot.image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 88, height: 112)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(alignment: .topTrailing) {
                                    Button {
                                        draft.selectedImages.removeAll { $0 == screenshot.item }
                                        screenshots.removeAll { $0.id == screenshot.id }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.title3)
                                            .symbolRenderingMode(.palette)
                                            .foregroundStyle(.white, Color.black.opacity(0.65))
                                            .frame(width: 44, height: 44)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(AppLocalization.string("Remove screenshot"))
                                }
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .accessibilityIdentifier("feedback.attachments")
            }
        } header: {
            Text(AppLocalization.string("Screenshots (optional)"))
        } footer: {
            Text(AppLocalization.string("Attach up to five screenshots to help illustrate your feedback."))
                .foregroundStyle(DriftTheme.subtle)
        }
        .driftSettingsSection()
    }

    private var systemInfoSection: some View {
        Section {
            DisclosureGroup(isExpanded: $showsSystemInfo) {
                LabeledContent(AppLocalization.string("App version"), value: systemInfo.appVersion)
                LabeledContent(AppLocalization.string("Device"), value: systemInfo.device)
                LabeledContent(AppLocalization.string("iOS version"), value: systemInfo.systemVersion)
                LabeledContent(AppLocalization.string("Region"), value: systemInfo.locale)
            } label: {
                SettingsRowLabel("System information", symbol: "info.circle")
            }
            .tint(.primary)
            .accessibilityIdentifier("feedback.systemInfo")
        } footer: {
            Text(AppLocalization.string("App version, device, iOS version and region are included with your feedback to help us diagnose issues."))
                .foregroundStyle(DriftTheme.subtle)
        }
        .driftSettingsSection()
    }

    private var isLoadingImages: Bool { loadedSelection != draft.selectedImages }
    private var canSend: Bool { draft.hasSummary && !isLoadingImages }

    private var payload: FeedbackMailPayload {
        FeedbackMailPayload.make(kind: draft.kind, title: draft.summary, details: draft.details,
                                 systemInfo: systemInfo, attachments: screenshots.map(\.attachment))
    }

    private func prepareFeedback() {
        guard canSend else { return }
        focusedField = nil
        mailResult = nil
        if FeedbackMailView.canSendMail {
            mail = payload
        } else {
            showsMailFallback = true
        }
    }

    private func handleMailDismissed() {
        switch mailResult {
        case .sent:
            draft.clear()
            notice = .sent
        case .failed: notice = .failed
        case .saved, .cancelled, nil: break
        }
        mailResult = nil
    }

    @MainActor private func loadScreenshots() async {
        let selectedImages = draft.selectedImages
        var loaded: [FeedbackScreenshot] = []
        for item in selectedImages {
            if let existing = screenshots.first(where: { $0.item == item }) {
                loaded.append(existing)
                continue
            }
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data),
                  let attachmentData = image.jpegData(compressionQuality: 0.85) else { continue }
            guard !Task.isCancelled else { return }
            loaded.append(FeedbackScreenshot(item: item, image: image, attachment: FeedbackAttachment(
                data: attachmentData, mimeType: "image/jpeg", fileName: "Pink-Noise-Screenshot-\(UUID().uuidString).jpg"
            )))
        }
        guard !Task.isCancelled, selectedImages == draft.selectedImages else { return }
        screenshots = loaded
        loadedSelection = selectedImages
        if loaded.count != selectedImages.count { notice = .imageFailed }
    }
}

private struct FeedbackScreenshot: Identifiable {
    let item: PhotosPickerItem
    let image: UIImage
    let attachment: FeedbackAttachment
    var id: UUID { attachment.id }
}

private enum FeedbackNotice {
    case sent, copied, failed, mailUnavailable, imageFailed

    var title: String {
        switch self {
        case .sent: AppLocalization.string("Feedback sent")
        case .copied: AppLocalization.string("Feedback copied")
        case .failed, .mailUnavailable: AppLocalization.string("Unable to send email")
        case .imageFailed: AppLocalization.string("Unable to load screenshot")
        }
    }

    var message: String {
        switch self {
        case .sent: AppLocalization.string("Thank you for your feedback. We will take a look.")
        case .copied: AppLocalization.string("Paste the feedback into your email app. Add any screenshots before sending.")
        case .failed, .mailUnavailable: AppLocalization.string("Your feedback is still here. You can try again or copy it to send from another email app.")
        case .imageFailed: AppLocalization.string("Some images could not be loaded. Please choose them again.")
        }
    }
}
