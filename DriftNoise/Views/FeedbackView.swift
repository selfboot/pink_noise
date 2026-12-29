import PhotosUI
import SwiftUI

struct FeedbackView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var kind: FeedbackKind = .general
    @State private var summary = ""
    @State private var details = ""
    @State private var selectedImages: [PhotosPickerItem] = []
    @State private var screenshots: [FeedbackScreenshot] = []
    @State private var isLoadingImages = false
    @State private var showsSystemInfo = false
    @State private var mail: FeedbackMailPayload?
    @State private var mailResult: FeedbackMailResult?
    @State private var showsMailFallback = false
    @State private var notice: FeedbackNotice?
    @FocusState private var focusedField: Field?
    private let systemInfo = FeedbackSystemInfo.current

    private enum Field: Hashable { case summary, details }

    var body: some View {
        List {
            Section {
                SettingsPickerRow("Type", symbol: kind.symbol, selection: $kind, selectedTitle: kind.title) {
                    ForEach(FeedbackKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .accessibilityIdentifier("feedback.type")
            } header: {
                Text(AppLocalization.string("Feedback type"))
            }
            .driftSettingsSection()

            Section {
                TextField(AppLocalization.string("Brief summary"), text: $summary,
                          prompt: Text(AppLocalization.string("Brief summary"))
                            .foregroundColor(Color(uiColor: .secondaryLabel)))
                    .textInputAutocapitalization(.sentences)
                    .focused($focusedField, equals: .summary)
                    .accessibilityIdentifier("feedback.summary")

                ZStack(alignment: .topLeading) {
                    if details.isEmpty {
                        Text(AppLocalization.string("Please describe your feedback in detail…"))
                            .foregroundStyle(.secondary)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $details)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 140)
                        .focused($focusedField, equals: .details)
                        .accessibilityLabel(AppLocalization.string("Details"))
                        .accessibilityIdentifier("feedback.details")
                }
            } header: {
                Text(AppLocalization.string("Details"))
            } footer: {
                Text(AppLocalization.string("Please include any steps that help us understand your feedback."))
            }
            .driftSettingsSection()

            screenshotSection
            systemInfoSection

            Section {
                Button(action: prepareFeedback) {
                    Label(AppLocalization.string("Send feedback"), systemImage: "paperplane.fill")
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .padding(.vertical, 14)
                        .padding(.horizontal, 16)
                        .foregroundStyle(DriftTheme.primaryActionForeground)
                        .background(DriftTheme.primaryActionBackground, in: RoundedRectangle(cornerRadius: 16))
                        .opacity(canSend ? 1 : 0.45)
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityIdentifier("feedback.send")
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        .driftSettingsList()
        .driftNavigationTitle(AppLocalization.string("Feedback"))
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("feedback.screen")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(AppLocalization.string("Cancel")) { dismiss() }
                    .tint(.primary)
                    .accessibilityIdentifier("feedback.close")
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(AppLocalization.string("Done")) { focusedField = nil }
                    .tint(.primary)
                    .accessibilityIdentifier("feedback.keyboardDone")
            }
        }
        .task(id: selectedImages) { await loadScreenshots() }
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
        .tint(.primary)
    }

    private var screenshotSection: some View {
        Section {
            PhotosPicker(selection: $selectedImages, maxSelectionCount: 5, matching: .images) {
                HStack(spacing: 12) {
                    SettingsRowLabel("Add screenshots", symbol: "photo.badge.plus")
                    Spacer(minLength: 8)
                    if isLoadingImages {
                        ProgressView().tint(.primary)
                    } else {
                        Text("\(screenshots.count)/5")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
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
                                        selectedImages.removeAll { $0 == screenshot.item }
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
        }
        .driftSettingsSection()
    }

    private var canSend: Bool {
        !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLoadingImages
    }

    private var payload: FeedbackMailPayload {
        FeedbackMailPayload.make(kind: kind, title: summary, details: details,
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
        case .sent: notice = .sent
        case .failed: notice = .failed
        case .saved, .cancelled, nil: break
        }
        mailResult = nil
    }

    @MainActor private func loadScreenshots() async {
        isLoadingImages = true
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
        guard !Task.isCancelled else { return }
        screenshots = loaded
        isLoadingImages = false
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
