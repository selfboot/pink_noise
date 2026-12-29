import MessageUI
import SwiftUI

// Explicit review actions use the App Store's write-review destination.
// https://developer.apple.com/documentation/storekit/requesting-app-store-reviews
enum DriftAppLinks {
    static let review = URL(string: "https://apps.apple.com/app/id6804721972?action=write-review")!
}

enum FeedbackKind: String, CaseIterable, Identifiable {
    case bug = "Bug report"
    case feature = "Feature request"
    case general = "General feedback"

    var id: String { rawValue }
    var title: String { AppLocalization.string(rawValue) }
    var symbol: String {
        switch self {
        case .bug: "ladybug"
        case .feature: "lightbulb"
        case .general: "bubble.left"
        }
    }
    var subjectPrefix: String {
        switch self {
        case .bug: "[Bug]"
        case .feature: "[Feature]"
        case .general: "[Feedback]"
        }
    }
}

struct FeedbackAttachment: Identifiable {
    let id = UUID()
    let data: Data
    let mimeType: String
    let fileName: String
}

struct FeedbackSystemInfo {
    let appVersion: String
    let device: String
    let systemVersion: String
    let locale: String

    @MainActor static var current: FeedbackSystemInfo {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return FeedbackSystemInfo(
            appVersion: "\(version) (\(build))",
            device: UIDevice.current.model,
            systemVersion: UIDevice.current.systemVersion,
            locale: Locale.current.identifier
        )
    }

    var formatted: String {
        [
            "\(AppLocalization.string("App version")): \(appVersion)",
            "\(AppLocalization.string("Device")): \(device)",
            "iOS: \(systemVersion)",
            "\(AppLocalization.string("Region")): \(locale)"
        ].joined(separator: "\n")
    }
}

struct FeedbackMailPayload: Identifiable {
    let id = UUID()
    let recipients: [String]
    let subject: String
    let body: String
    let attachments: [FeedbackAttachment]
    static let email = "xuezaigds@gmail.com"

    static func make(
        kind: FeedbackKind,
        title: String,
        details: String,
        systemInfo: FeedbackSystemInfo,
        attachments: [FeedbackAttachment] = []
    ) -> FeedbackMailPayload {
        let summary = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let description = details.trimmingCharacters(in: .whitespacesAndNewlines)
        return FeedbackMailPayload(
            recipients: [email],
            subject: "\(kind.subjectPrefix) Pink Noise · \(summary)",
            body: [summary, description, systemInfo.formatted]
                .filter { !$0.isEmpty }
                .joined(separator: "\n\n"),
            attachments: attachments
        )
    }

    var mailtoURL: URL? {
        // Encode reserved separators so user-entered &, +, # and newlines
        // remain message text instead of becoming additional URL parameters.
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        guard let subject = subject.addingPercentEncoding(withAllowedCharacters: allowed),
              let body = body.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "mailto:\(recipients.joined(separator: ","))?subject=\(subject)&body=\(body)")
    }

    var copyText: String {
        "\(recipients.joined(separator: ", "))\n\(subject)\n\n\(body)"
    }
}

enum FeedbackMailResult {
    case sent, saved, cancelled, failed
}

struct FeedbackMailView: UIViewControllerRepresentable {
    let payload: FeedbackMailPayload
    let onFinish: (FeedbackMailResult) -> Void

    static var canSendMail: Bool { MFMailComposeViewController.canSendMail() }

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let composer = MFMailComposeViewController()
        composer.mailComposeDelegate = context.coordinator
        composer.setToRecipients(payload.recipients)
        composer.setSubject(payload.subject)
        composer.setMessageBody(payload.body, isHTML: false)
        for attachment in payload.attachments {
            composer.addAttachmentData(attachment.data, mimeType: attachment.mimeType, fileName: attachment.fileName)
        }
        return composer
    }

    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        private let onFinish: (FeedbackMailResult) -> Void
        init(onFinish: @escaping (FeedbackMailResult) -> Void) { self.onFinish = onFinish }

        func mailComposeController(_ controller: MFMailComposeViewController,
                                   didFinishWith result: MFMailComposeResult, error: Error?) {
            guard error == nil else { onFinish(.failed); return }
            switch result {
            case .sent: onFinish(.sent)
            case .saved: onFinish(.saved)
            case .cancelled: onFinish(.cancelled)
            case .failed: onFinish(.failed)
            @unknown default: onFinish(.failed)
            }
        }
    }
}
