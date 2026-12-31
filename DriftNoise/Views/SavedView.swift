import SwiftData
import SwiftUI

struct SavedView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var purchases: PurchaseManager
    @Query(sort: \SceneRecord.updatedAt, order: .reverse) private var scenes: [SceneRecord]
    @State private var sceneToRename: SceneRecord?
    @State private var renameText = ""
    @State private var pendingDuplicate: SoundSceneSnapshot?
    @State private var pendingDeleteScene: SceneRecord?

    var body: some View {
        List {
            if scenes.isEmpty {
                VStack(spacing: 16) {
                    FrequencyOrb(isPlaying: false, size: 128)
                    Text("Save your first scene")
                        .font(.title2.bold())
                    Text("Open Studio, shape a mix, and keep it for later.")
                        .font(.subheadline)
                        .foregroundStyle(DriftTheme.subtle)
                        .multilineTextAlignment(.center)
                    Button("Open Studio") { model.showStudio = true }
                        .buttonStyle(.borderedProminent)
                        .tint(DriftTheme.accent)
                        .foregroundStyle(DriftTheme.onAccent)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .savedListRow(bottom: 16)
            } else {
                savedHeading
                    .savedListRow(bottom: 10)

                ForEach(scenes) { scene in
                    SavedSceneRow(
                        scene: scene,
                        play: { play(scene) },
                        rename: {
                            renameText = scene.name
                            sceneToRename = scene
                        },
                        duplicate: { duplicate(scene) },
                        requestDelete: { pendingDeleteScene = scene }
                    )
                    .savedListRow(bottom: 10)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            pendingDeleteScene = scene
                        } label: {
                            Label(AppLocalization.string("Delete"), systemImage: "trash")
                        }
                        .tint(.red)
                        .accessibilityIdentifier("saved.delete.\(scene.id.uuidString)")
                    }
                }

                if !purchases.isPro {
                    Button { model.showPaywall = true } label: {
                        Label("Unlock unlimited scenes", systemImage: "sparkles")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DriftTheme.accent)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .savedListRow(bottom: 4)
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                Text("Recommended").font(.headline).accessibilityAddTraits(.isHeader)
                RecommendedScenes { preset in
                    model.requestPreset(preset, isPro: purchases.isPro)
                }
            }
            .savedListRow(top: 14, bottom: 16)
        }
        .listStyle(.plain)
        .contentMargins(.top, DriftTheme.tabTopSpacing, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .driftBackground()
        .accessibilityIdentifier("saved.screen")
        .alert("Rename scene", isPresented: Binding(
            get: { sceneToRename != nil },
            set: { if !$0 { sceneToRename = nil } }
        )) {
            TextField("Scene name", text: $renameText)
            Button("Cancel", role: .cancel) { sceneToRename = nil }
            Button("Save") { renameSelectedScene() }
        }
        .alert(
            AppLocalization.string("Delete this scene?"),
            isPresented: Binding(
                get: { pendingDeleteScene != nil },
                set: { _ in }
            )
        ) {
            Button(AppLocalization.string("Cancel"), role: .cancel) {
                pendingDeleteScene = nil
            }
            Button(AppLocalization.string("Delete scene"), role: .destructive) {
                guard let scene = pendingDeleteScene else { return }
                pendingDeleteScene = nil
                delete(scene)
            }
        } message: {
            Text(AppLocalization.string("This permanently deletes the saved scene. This action cannot be undone."))
        }
        .onChange(of: purchases.isPro) { _, isPro in
            if isPro, let pendingDuplicate {
                duplicateSnapshot(pendingDuplicate)
                self.pendingDuplicate = nil
            }
        }
        .onChange(of: model.showPaywall) { _, isPresented in
            if !isPresented, !purchases.isPro {
                pendingDuplicate = nil
            }
        }
    }

    private var savedHeading: some View {
        let count = purchases.isPro
            ? AppLocalization.string("Unlimited")
            : String(format: AppLocalization.string(scenes.count > 1 ? "%d saved" : "%d of 1 free"),
                     scenes.count)
        let stacked = dynamicTypeSize >= .xxLarge
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        return HStack(spacing: 10) {
            layout {
                Text("Your scenes")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                if !stacked { Spacer(minLength: 0) }
                Text(count)
                    .font(.caption)
                    .foregroundStyle(DriftTheme.subtle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: addScene) {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(DriftTheme.onAccent)
                    .frame(width: 38, height: 38)
                    .background(DriftTheme.accent, in: Circle())
                    .padding(3)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AppLocalization.string("Add scene"))
            .accessibilityIdentifier("saved.addScene")
        }
    }

    private func addScene() {
        guard purchases.isPro || scenes.isEmpty else {
            model.showPaywall = true
            return
        }
        model.showStudio = true
    }

    private func play(_ scene: SceneRecord) {
        let snapshot = repairedSnapshot(for: scene)
        if !snapshot.requiresPro || purchases.isPro {
            scene.lastPlayedAt = .now
            _ = saveContext(action: "play")
        }
        model.requestScene(snapshot, isPro: purchases.isPro)
        if snapshot.layers.contains(where: { $0.source.isUnavailable }) {
            model.toastMessage = AppLocalization.string("This scene contains a missing sound. Open Studio to replace it.")
        }
    }

    private func repairedSnapshot(for scene: SceneRecord) -> SoundSceneSnapshot {
        let originalLayers = scene.layers
        let normalizedLayers = SoundSceneSafety.normalizedLayers(originalLayers)
        let normalizedMasterVolume = SoundSceneSafety.normalizedMasterVolume(scene.masterVolume)
        if originalLayers != normalizedLayers || scene.masterVolume != normalizedMasterVolume {
            scene.layers = normalizedLayers
            scene.masterVolume = normalizedMasterVolume
            _ = saveContext(action: "repair")
        }
        return SoundSceneSnapshot(
            id: scene.id,
            name: scene.name,
            layers: normalizedLayers,
            masterVolume: normalizedMasterVolume,
            updatedAt: scene.updatedAt
        )
    }

    private func duplicate(_ scene: SceneRecord) {
        guard purchases.isPro else {
            pendingDuplicate = scene.snapshot
            model.showPaywall = true
            return
        }
        duplicateSnapshot(scene.snapshot)
    }

    private func duplicateSnapshot(_ snapshot: SoundSceneSnapshot) {
        let copyName = String(format: AppLocalization.string("%@ Copy"), snapshot.name)
        context.insert(SceneRecord(
            name: copyName,
            layers: snapshot.layers,
            masterVolume: snapshot.masterVolume
        ))
        if saveContext(action: "duplicate") {
            model.toastMessage = String(format: AppLocalization.string("Saved %@"), copyName)
        }
    }

    private func delete(_ scene: SceneRecord) {
        model.deleteScene(id: scene.id) {
            context.delete(scene)
            return saveContext(action: "delete")
        }
    }

    private func renameSelectedScene() {
        guard let sceneToRename else { return }
        let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        sceneToRename.name = trimmed
        sceneToRename.updatedAt = .now
        guard saveContext(action: "rename") else { return }
        if model.activeSceneIdentifier == sceneToRename.id {
            model.markSceneActive(id: sceneToRename.id, name: trimmed)
        }
        self.sceneToRename = nil
    }

    @discardableResult
    private func saveContext(action: String) -> Bool {
        do {
            try context.save()
            return true
        } catch {
            let nsError = error as NSError
            DiagnosticLog.shared.record(
                "scene.save_failed action=\(action) domain=\(nsError.domain) code=\(nsError.code)"
            )
            context.rollback()
            model.toastMessage = AppLocalization.string("The scene could not be saved. Please try again.")
            return false
        }
    }
}

private struct SavedSceneRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let scene: SceneRecord
    let play: () -> Void
    let rename: () -> Void
    let duplicate: () -> Void
    let requestDelete: () -> Void

    var body: some View {
        let layers = scene.layers
        let selected = model.activeSceneIdentifier == scene.id && model.previewingSource == nil
        let playing = selected && model.audio.isPlaying
        return Button(action: play) {
            HStack(spacing: 12) {
                SoundThumbnail(source: NowPlayingPresentation.coverSource(for: layers), size: 50)
                VStack(alignment: .leading, spacing: 4) {
                    Text(scene.name)
                        .font(.headline)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    Text(layers.map(\.source.title).joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(DriftTheme.subtle)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                }
                Spacer(minLength: 8)
                Image(systemName: playing ? "waveform" : selected ? "checkmark" : "play.fill")
                    .font(.system(size: selected ? 16 : 13, weight: .semibold))
                    .foregroundStyle(selected ? DriftTheme.onAccent : DriftTheme.accent)
                    .frame(width: 36, height: 36)
                    .background(selected ? DriftTheme.accent : DriftTheme.secondarySurface, in: Circle())
                    .accessibilityHidden(true)
            }
            .padding(12)
            .driftPanel(radius: 18, tint: selected ? DriftTheme.accent : .clear)
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(DriftTheme.accent.opacity(0.65), lineWidth: 1.5)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(AppLocalization.string("Rename"), action: rename)
            Button(AppLocalization.string("Duplicate"), action: duplicate)
            Button(AppLocalization.string("Delete"), role: .destructive, action: requestDelete)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityValue(selected ? AppLocalization.string(playing ? "Playing" : "Paused") : "")
        .accessibilityIdentifier("saved.scene.\(scene.id.uuidString)")
    }
}

private extension View {
    func savedListRow(top: CGFloat = 0, bottom: CGFloat = 0) -> some View {
        listRowInsets(EdgeInsets(top: top, leading: 18, bottom: bottom, trailing: 18))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}
