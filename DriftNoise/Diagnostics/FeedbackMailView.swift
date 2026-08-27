import MessageUI
import SwiftUI

struct FeedbackMailPayload: Identifiable {
    let id = UUID()
    let recipients: [String]
    let subject: String
    let body: String
    let diagnostics: Data
    let diagnosticsFileName: String

    static func make(diagnostics: String, version: String) -> FeedbackMailPayload {
        FeedbackMailPayload(
            recipients: ["xuezaigds@gmail.com"],
            subject: "Drift feedback · \(version)",
            body: AppLocalization.string(
                "Please describe what happened and how to reproduce it. A local diagnostics file is attached automatically; it contains technical playback events but no scene names or other text you entered."
            ) + "\n\n",
            diagnostics: Data(diagnostics.utf8),
            diagnosticsFileName: "Drift-Diagnostics.txt"
        )
    }
}

struct FeedbackMailView: UIViewControllerRepresentable {
    let payload: FeedbackMailPayload
    let onFinish: () -> Void

    static var canSendMail: Bool { MFMailComposeViewController.canSendMail() }

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let composer = MFMailComposeViewController()
        composer.mailComposeDelegate = context.coordinator
        composer.setToRecipients(payload.recipients)
        composer.setSubject(payload.subject)
        composer.setMessageBody(payload.body, isHTML: false)
        composer.addAttachmentData(
            payload.diagnostics,
            mimeType: "text/plain",
            fileName: payload.diagnosticsFileName
        )
        return composer
    }

    func updateUIViewController(
        _ uiViewController: MFMailComposeViewController,
        context: Context
    ) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        private let onFinish: () -> Void

        init(onFinish: @escaping () -> Void) {
            self.onFinish = onFinish
        }

        func mailComposeController(
            _ controller: MFMailComposeViewController,
            didFinishWith result: MFMailComposeResult,
            error: Error?
        ) {
            onFinish()
        }
    }
}
