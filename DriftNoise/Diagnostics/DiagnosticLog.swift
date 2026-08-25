import CoreTransferable
import Foundation
import UniformTypeIdentifiers

@MainActor
final class DiagnosticLog {
    static let shared = DiagnosticLog()

    private var entries: [String] = []
    private let formatter = ISO8601DateFormatter()

    private init() {}

    func record(_ event: String) {
        entries.append("\(formatter.string(from: .now)) \(event)")
        if entries.count > 200 {
            entries.removeFirst(entries.count - 200)
        }
    }

    var exportText: String {
        let header = "Drift diagnostics\nGenerated: \(formatter.string(from: .now))\n"
        return header + (entries.isEmpty ? "No diagnostic events recorded." : entries.joined(separator: "\n"))
    }
}

struct DiagnosticsExport: Transferable {
    let contents: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { export in
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("Drift-Diagnostics.txt")
            try export.contents.write(to: url, atomically: true, encoding: .utf8)
            return SentTransferredFile(url)
        }
    }
}
