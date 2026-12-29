import AppIntents
import SwiftData

enum DriftShortcutScene: String, AppEnum {
    case deepRest
    case softFocus
    case quietCabin

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Drift scene")
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .deepRest: "Deep Rest",
        .softFocus: "Soft Focus",
        .quietCabin: "Quiet Cabin"
    ]

    var preset: ListeningPreset {
        switch self {
        case .deepRest: .deepRest
        case .softFocus: .softFocus
        case .quietCabin: .quietCabin
        }
    }
}

struct PlayDriftSceneIntent: AppIntent {
    static let title: LocalizedStringResource = "Play a Drift Scene"
    static let description = IntentDescription(
        "Opens Drift and starts a selected offline noise scene. Drift Pro is required."
    )
    static let openAppWhenRun = true

    @Parameter(title: "Scene")
    var scene: DriftShortcutScene

    func perform() async throws -> some IntentResult & ProvidesDialog {
        ShortcutRequestStore.request(scene.preset)
        // Use the same system localization as the surrounding Siri dialog.
        let name = DriftShortcutScene.caseDisplayRepresentations[scene].map {
            String(localized: $0.title)
        } ?? scene.preset.name
        return .result(dialog: "Opening \(name) in Drift.")
    }
}

struct DriftSavedSceneEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Saved Drift scene")
    static let defaultQuery = DriftSavedSceneQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct DriftSavedSceneQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [DriftSavedSceneEntity] {
        let wanted = Set(identifiers)
        return try await fetchAll().filter { wanted.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [DriftSavedSceneEntity] {
        let all = try await fetchAll()
        guard !string.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(string) }
    }

    func suggestedEntities() async throws -> [DriftSavedSceneEntity] {
        try await fetchAll()
    }

    @MainActor
    private func fetchAll() throws -> [DriftSavedSceneEntity] {
        let container = try ModelContainer(for: SceneRecord.self)
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<SceneRecord>()
        return try context.fetch(descriptor).sorted {
            $0.updatedAt > $1.updatedAt
        }.map {
            DriftSavedSceneEntity(id: $0.id, name: $0.name)
        }
    }
}

struct PlaySavedDriftSceneIntent: AppIntent {
    static let title: LocalizedStringResource = "Play a Saved Drift Scene"
    static let description = IntentDescription(
        "Opens Drift and starts one of your saved scenes. Drift Pro is required."
    )
    static let openAppWhenRun = true

    @Parameter(title: "Saved Scene")
    var scene: DriftSavedSceneEntity

    func perform() async throws -> some IntentResult & ProvidesDialog {
        ShortcutRequestStore.request(savedSceneID: scene.id)
        return .result(dialog: "Opening \(scene.name) in Drift.")
    }
}

struct DriftAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PlayDriftSceneIntent(),
            phrases: [
                "Play a scene with \(.applicationName)",
                "Start noise with \(.applicationName)",
                "Open my quiet scene in \(.applicationName)"
            ],
            shortTitle: "Play Scene",
            systemImageName: "waveform"
        )
        AppShortcut(
            intent: PlaySavedDriftSceneIntent(),
            phrases: [
                "Play my saved scene with \(.applicationName)",
                "Start a saved noise scene in \(.applicationName)"
            ],
            shortTitle: "Play Saved Scene",
            systemImageName: "bookmark.fill"
        )
    }
}
