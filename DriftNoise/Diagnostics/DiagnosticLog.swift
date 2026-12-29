import CoreTransferable
import Foundation
import UIKit
import UniformTypeIdentifiers

@MainActor
final class DiagnosticLog {
    static let shared = DiagnosticLog(defaults: .standard)

    private var entries: [String] = []
    private let formatter = ISO8601DateFormatter()
    private let defaults: UserDefaults
    private let storageKey: String

    init(
        defaults: UserDefaults,
        storageKey: String = "drift.diagnostics.events"
    ) {
        self.defaults = defaults
        self.storageKey = storageKey
        entries = Array((defaults.stringArray(forKey: storageKey) ?? []).suffix(200))
    }

    func record(_ event: String) {
        entries.append("\(formatter.string(from: .now)) \(event)")
        if entries.count > 200 {
            entries.removeFirst(entries.count - 200)
        }
        defaults.set(entries, forKey: storageKey)
    }

    var eventCount: Int { entries.count }

    var exportText: String {
        exportText(contextLines: [])
    }

    func exportText(contextLines: [String]) -> String {
        let bundle = Bundle.main
        let version = bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        let build = bundle.infoDictionary?["CFBundleVersion"] as? String ?? "unknown"
        let environment = [
            "app_version=\(version)",
            "app_build=\(build)",
            "system=\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
            "device_family=\(UIDevice.current.model)",
            "low_power_mode=\(ProcessInfo.processInfo.isLowPowerModeEnabled)",
            "thermal_state=\(thermalStateName(ProcessInfo.processInfo.thermalState))"
        ]
        let events = entries.isEmpty
            ? "No diagnostic events recorded."
            : entries.joined(separator: "\n")
        return [
            "Pink Noise diagnostics",
            "Generated: \(formatter.string(from: .now))",
            "",
            "[Environment]",
            environment.joined(separator: "\n"),
            "",
            "[Audio state]",
            contextLines.isEmpty ? "Not captured." : contextLines.joined(separator: "\n"),
            "",
            "[Recent events: \(entries.count)/200]",
            events
        ].joined(separator: "\n")
    }

    private func thermalStateName(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }
}

struct DiagnosticsExport: Transferable {
    let contents: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { export in
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("Pink-Noise-Diagnostics.txt")
            try export.contents.write(to: url, atomically: true, encoding: .utf8)
            return SentTransferredFile(url)
        }
    }
}
