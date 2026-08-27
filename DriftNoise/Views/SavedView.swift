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
    @State private var deletedScene: SoundSceneSnapshot?
    @State private var pendingDuplicate: SoundSceneSnapshot?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                DriftPageHeader(
                    title: "Saved",
                    subtitle: "Your quiet places, ready when you are."
                )

                recommendedScenes

                if scenes.isEmpty {
                    VStack(spacing: 16) {
                        FrequencyOrb(isPlaying: false, size: 128)
                        Text("Save your first scene")
                            .font(.title2.bold())
                        Text("Open Studio, shape a mix, and keep it for later.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("Open Studio") { model.showStudio = true }
                            .buttonStyle(.borderedProminent)
                            .tint(DriftTheme.pink)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 64)
                } else {
                    if let recentScene {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Recently played").font(.headline)
                            Button { play(recentScene) } label: {
                                HStack(spacing: 14) {
                                    FrequencyOrb(isPlaying: model.audio.isPlaying, size: 58)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(recentScene.name).font(.headline)
                                        Text(recentScene.layers.map(\.source.title).joined(separator: " · "))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Image(systemName: "play.fill")
                                }
                                .padding(14)
                                .background(DriftTheme.secondarySurface, in: RoundedRectangle(cornerRadius: 20))
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(AppLocalization.string("Rename")) {
                                    renameText = recentScene.name
                                    sceneToRename = recentScene
                                }
                                Button(AppLocalization.string("Duplicate")) { duplicate(recentScene) }
                                Button(AppLocalization.string("Delete"), role: .destructive) { delete(recentScene) }
                            }
                        }
                    }

                    HStack {
                        Text("Your scenes").font(.headline)
                        Spacer()
                        Text(sceneLimitStatus)
                            .font(.caption).foregroundStyle(.secondary)
                    }

                    VStack(spacing: 0) {
                        ForEach(scenes) { scene in
                            SavedSceneRow(
                                scene: scene,
                                play: { play(scene) },
                                rename: {
                                    renameText = scene.name
                                    sceneToRename = scene
                                },
                                duplicate: { duplicate(scene) },
                                delete: { delete(scene) }
                            )
                            if scene.id != scenes.last?.id { Divider().padding(.leading, 68) }
                        }
                    }
                    .background(DriftTheme.surface, in: RoundedRectangle(cornerRadius: 20))
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(DriftTheme.hairline))

                    if !purchases.isPro {
                        Button { model.showPaywall = true } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "sparkles")
                                    .font(.headline)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Unlock unlimited scenes")
                                        .font(.headline)
                                    Text("One-time purchase · No subscription")
                                        .font(.caption)
                                        .opacity(0.76)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.bold))
                            }
                            .foregroundStyle(DriftTheme.primaryActionForeground)
                            .padding(.horizontal, 16)
                            .frame(maxWidth: .infinity, minHeight: 64)
                            .background(
                                DriftTheme.primaryActionBackground,
                                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    if let deletedScene {
                        HStack {
                            Text("Scene deleted").font(.caption)
                            Spacer()
                            Button("Undo") { restore(deletedScene) }
                                .font(.caption.weight(.semibold))
                        }
                        .padding(14)
                        .background(DriftTheme.secondarySurface, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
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

    private var recentScene: SceneRecord? {
        scenes
            .filter { $0.lastPlayedAt != nil }
            .max { ($0.lastPlayedAt ?? .distantPast) < ($1.lastPlayedAt ?? .distantPast) }
    }

    private var sceneLimitStatus: String {
        if purchases.isPro { return AppLocalization.string("Unlimited") }
        if scenes.count >= 1 { return AppLocalization.string("Free scene limit reached") }
        return String(format: AppLocalization.string("%d of 1 free"), scenes.count)
    }

    private var recommendedScenes: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recommended").font(.headline)
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 10) {
                    ForEach(ListeningPreset.allCases) { preset in
                        recommendedButton(preset, compact: false)
                    }
                }
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(ListeningPreset.allCases) { preset in
                            recommendedButton(preset, compact: true)
                                .containerRelativeFrame(.horizontal, count: 2, span: 1, spacing: 10)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
            }
        }
    }

    private func recommendedButton(
        _ preset: ListeningPreset,
        compact: Bool
    ) -> some View {
        Button {
            model.requestPreset(preset, isPro: purchases.isPro)
        } label: {
            Group {
                if compact {
                    VStack(alignment: .leading, spacing: 7) {
                        recommendedContent(preset)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(spacing: 14) {
                        Image(systemName: preset.symbol)
                            .foregroundStyle(DriftTheme.pink)
                            .frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(preset.name).font(.headline)
                            Text(preset.detail).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "play.fill").font(.caption)
                    }
                }
            }
            .padding(12)
            .background(DriftTheme.surface, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(DriftTheme.hairline))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func recommendedContent(_ preset: ListeningPreset) -> some View {
        Image(systemName: preset.symbol)
            .foregroundStyle(DriftTheme.pink)
        Text(preset.name)
            .font(.subheadline.weight(.semibold))
        Text(preset.detail)
            .font(.caption2)
            .foregroundStyle(.secondary)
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
        deletedScene = scene.snapshot
        model.sceneWasDeleted(id: scene.id)
        context.delete(scene)
        _ = saveContext(action: "delete")
    }

    private func restore(_ snapshot: SoundSceneSnapshot) {
        context.insert(SceneRecord(
            id: snapshot.id,
            name: snapshot.name,
            layers: snapshot.layers,
            updatedAt: snapshot.updatedAt,
            masterVolume: snapshot.masterVolume
        ))
        if saveContext(action: "restore") { deletedScene = nil }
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
    let scene: SceneRecord
    let play: () -> Void
    let rename: () -> Void
    let duplicate: () -> Void
    let delete: () -> Void

    @State private var settledOffset: CGFloat = 0
    @GestureState private var dragOffset: CGFloat = 0

    private let actionWidth: CGFloat = 94

    var body: some View {
        ZStack(alignment: .trailing) {
            HStack(spacing: 12) {
                Image(systemName: scene.layers.first?.source.symbol ?? "waveform")
                    .foregroundStyle(DriftTheme.pink)
                    .frame(width: 42, height: 42)
                    .background(DriftTheme.pink.opacity(0.15), in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 4) {
                    Text(scene.name)
                        .font(.headline)
                        .lineLimit(1)
                    Text(scene.layers.map(\.source.title).joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Image(systemName: "play.fill").font(.caption)
            }
            .padding(.horizontal, 14)
            .padding(.trailing, revealWidth)
            .frame(minHeight: 70)
            .background(DriftTheme.surface)
            .contentShape(Rectangle())
            .onTapGesture {
                if settledOffset < 0 {
                    withAnimation(.snappy(duration: 0.2)) { settledOffset = 0 }
                } else {
                    play()
                }
            }
            .contextMenu {
                Button(AppLocalization.string("Rename"), action: rename)
                Button(AppLocalization.string("Duplicate"), action: duplicate)
                Button(AppLocalization.string("Delete"), role: .destructive, action: delete)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("saved.scene.\(scene.id.uuidString)")

            Button(role: .destructive) {
                delete()
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "trash")
                        .font(.system(size: 16, weight: .semibold))
                    Text(AppLocalization.string("Delete"))
                        .font(.caption2.weight(.semibold))
                }
                .foregroundStyle(Color.red)
                .frame(width: actionWidth - 10, height: 58)
                .background(Color.red.opacity(0.09), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .stroke(Color.red.opacity(0.2))
                }
                .padding(.trailing, 4)
            }
            .buttonStyle(.plain)
            .offset(x: actionWidth + rowOffset)
            .opacity(revealProgress)
            .allowsHitTesting(revealProgress > 0.72)
            .accessibilityHidden(revealProgress <= 0.5)
            .accessibilityLabel(AppLocalization.string("Delete"))
            .accessibilityIdentifier("saved.delete.\(scene.id.uuidString)")
        }
        .frame(minHeight: 70)
        .clipped()
        .simultaneousGesture(swipeGesture)
    }

    private var rowOffset: CGFloat {
        min(0, max(-actionWidth, settledOffset + dragOffset))
    }

    private var revealWidth: CGFloat { -rowOffset }

    private var revealProgress: CGFloat {
        min(1, max(0, revealWidth / actionWidth))
    }

    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($dragOffset) { value, state, _ in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                state = value.translation.width
            }
            .onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                withAnimation(.snappy(duration: 0.24)) {
                    if settledOffset + value.translation.width < -actionWidth * 0.38 {
                        settledOffset = -actionWidth
                    } else {
                        settledOffset = 0
                    }
                }
            }
    }
}
