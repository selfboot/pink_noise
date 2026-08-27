import AppIntents
import Foundation

enum DriftControlPreset: String, AppEnum {
    case deepRest
    case softFocus
    case quietCabin

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Drift Scene")
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .deepRest: "Deep Rest",
        .softFocus: "Soft Focus",
        .quietCabin: "Quiet Cabin"
    ]
}

/// Opens the containing app and records the scene it should start.
///
/// Apple requires an `OpenIntent` used by a Control Widget to belong to both
/// the app and widget-extension targets. This file is therefore compiled into
/// both targets; unlike `OpenURLIntent`, it does not depend on a universal link.
struct OpenDriftControlIntent: OpenIntent {
    static let title: LocalizedStringResource = "Start Drift Scene"
    static let description = IntentDescription("Opens Drift and starts an offline sound scene.")

    @Parameter(title: "Scene")
    var target: DriftControlPreset

    init() {}

    init(target: DriftControlPreset) {
        self.target = target
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        DriftControlRequestStore.request(target)
        return .result()
    }
}

enum DriftControlRequestStore {
    private static let presetKey = "drift.shortcut.pendingPreset"
    private static let sceneKey = "drift.shortcut.pendingScene"
    private static let requestNotification = Notification.Name("drift.shortcut.request")

    static func request(_ preset: DriftControlPreset) {
        UserDefaults.standard.removeObject(forKey: sceneKey)
        UserDefaults.standard.set(preset.rawValue, forKey: presetKey)
        NotificationCenter.default.post(name: requestNotification, object: nil)
    }
}
