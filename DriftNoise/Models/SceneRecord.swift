import Foundation
import SwiftData

@Model
final class SceneRecord {
    @Attribute(.unique) var id: UUID
    var name: String
    var layersData: Data
    var createdAt: Date
    var updatedAt: Date
    var lastPlayedAt: Date?
    var masterVolume: Double = 0.78
    var schemaVersion: Int = 1

    init(
        id: UUID = UUID(),
        name: String,
        layers: [SoundLayer],
        createdAt: Date = .now,
        updatedAt: Date = .now,
        lastPlayedAt: Date? = nil,
        masterVolume: Double = 0.78
    ) {
        self.id = id
        self.name = name
        self.layersData = (try? JSONEncoder().encode(ScenePayload(version: 1, layers: layers))) ?? Data()
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastPlayedAt = lastPlayedAt
        self.masterVolume = masterVolume
        self.schemaVersion = 1
    }

    var layers: [SoundLayer] {
        get {
            if let payload = try? JSONDecoder().decode(ScenePayload.self, from: layersData) {
                return payload.layers
            }
            // Version 0 stored the layer array directly. Keep the fallback so a
            // pre-release build never destroys an existing scene during migration.
            return (try? JSONDecoder().decode([SoundLayer].self, from: layersData)) ?? []
        }
        set {
            layersData = (try? JSONEncoder().encode(ScenePayload(version: 1, layers: newValue))) ?? Data()
            schemaVersion = 1
            updatedAt = .now
        }
    }

    var snapshot: SoundSceneSnapshot {
        SoundSceneSnapshot(
            id: id,
            name: name,
            layers: layers,
            masterVolume: masterVolume,
            updatedAt: updatedAt
        )
    }
}

private struct ScenePayload: Codable {
    let version: Int
    let layers: [SoundLayer]
}
