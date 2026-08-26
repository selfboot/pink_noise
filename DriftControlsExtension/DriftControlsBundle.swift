import AppIntents
import SwiftUI
import WidgetKit

@main
struct DriftControlsBundle: WidgetBundle {
    var body: some Widget {
        DeepRestControl()
        SoftFocusControl()
        QuietCabinControl()
    }
}

private enum DriftControlPreset: String, AppEnum {
    case deepRest
    case softFocus
    case quietCabin

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Drift Scene")
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .deepRest: "Deep Rest",
        .softFocus: "Soft Focus",
        .quietCabin: "Quiet Cabin"
    ]

    var path: String { rawValue }
}

private struct StartDriftControlIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Start Drift Scene"
    static let description = IntentDescription("Starts an offline Drift sound scene.")

    @Parameter(title: "Scene")
    var preset: DriftControlPreset

    init() {}

    init(preset: DriftControlPreset) {
        self.preset = preset
    }

    func perform() async throws -> some IntentResult & OpensIntent {
        let url = URL(string: "driftnoise://play/\(preset.path)")!
        return .result(opensIntent: OpenURLIntent(url))
    }
}

private struct DeepRestControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.daemonzhao.driftnoise.control.deepRest") {
            ControlWidgetButton(action: StartDriftControlIntent(preset: .deepRest)) {
                Label("Deep Rest", systemImage: "moon.stars.fill")
            }
        }
        .displayName("Deep Rest")
        .description("Start a warm brown-noise and rain scene.")
    }
}

private struct SoftFocusControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.daemonzhao.driftnoise.control.softFocus") {
            ControlWidgetButton(action: StartDriftControlIntent(preset: .softFocus)) {
                Label("Soft Focus", systemImage: "scope")
            }
        }
        .displayName("Soft Focus")
        .description("Start a balanced pink-noise focus scene.")
    }
}

private struct QuietCabinControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.daemonzhao.driftnoise.control.quietCabin") {
            ControlWidgetButton(action: StartDriftControlIntent(preset: .quietCabin)) {
                Label("Quiet Cabin", systemImage: "airplane")
            }
        }
        .displayName("Quiet Cabin")
        .description("Start a steady offline travel scene.")
    }
}
