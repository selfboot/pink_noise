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

private struct DeepRestControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.daemonzhao.driftnoise.control.deepRest") {
            ControlWidgetButton(action: OpenDriftControlIntent(target: .deepRest)) {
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
            ControlWidgetButton(action: OpenDriftControlIntent(target: .softFocus)) {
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
            ControlWidgetButton(action: OpenDriftControlIntent(target: .quietCabin)) {
                Label("Quiet Cabin", systemImage: "airplane")
            }
        }
        .displayName("Quiet Cabin")
        .description("Start a steady offline travel scene.")
    }
}
