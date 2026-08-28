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
            PageHeader(
                title: AppLocalization.string("Saved"),
                subtitle: AppLocalization.string("Your quiet places, ready when you are.")
            )
            .accessibilityIdentifier("pageHeader.saved")
            .padding(.top, -18)
            .savedListRow(bottom: 18)

            recommendedScenes
                .savedListRow(bottom: 18)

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
                .savedListRow()
            } else {
                HStack {
                    Text("Your scenes").font(.headline)
                    Spacer()
                    Text(
                        purchases.isPro
                            ? AppLocalization.string("Unlimited")
                            : String(
                                format: AppLocalization.string("%d of 1 free"),
                                scenes.count
                            )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    Button(action: addScene) {
                        Image(systemName: "plus")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Color.black)
                            .frame(width: 38, height: 38)
                            .background(DriftTheme.pink, in: Circle())
                            .padding(3)
                    }
                    .buttonStyle(.plain)
                    .contentShape(Circle())
                    .accessibilityLabel(AppLocalization.string("Add scene"))
                    .accessibilityIdentifier("saved.addScene")
                }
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
                    Button("Unlock unlimited scenes") { model.showPaywall = true }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(DriftTheme.secondarySurface, in: RoundedRectangle(cornerRadius: 16))
                        .savedListRow(top: 8, bottom: 8)
                }

            }
        }
        .listStyle(.plain)
        .contentMargins(.top, 0, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        // Plain List contributes its own small top content inset. Compensate
        // so the shared PageHeader baseline matches the other root tabs.
        .safeAreaPadding(.top, 23)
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
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private func addScene() {
        guard purchases.isPro || scenes.isEmpty else {
            model.showPaywall = true
            return
        }
        model.showStudio = true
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
                    .frame(width: 132, alignment: .leading)
                } else {
                    HStack(spacing: 14) {
                        Image(systemName: preset.symbol)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(DriftTheme.pink)
                            .frame(width: 40, height: 40)
                            .background(DriftTheme.pink.opacity(0.12), in: Circle())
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
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(DriftTheme.pink)
            .frame(width: 30, height: 30)
            .background(DriftTheme.pink.opacity(0.12), in: Circle())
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
        model.sceneWasDeleted(id: scene.id)
        context.delete(scene)
        _ = saveContext(action: "delete")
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
    let requestDelete: () -> Void

    var body: some View {
        Button(action: play) {
            HStack(spacing: 12) {
                SceneThumbnail(isActive: false)
                VStack(alignment: .leading, spacing: 4) {
                    Text(scene.name)
                        .font(.headline)
                        .lineLimit(1)
                    Text(scene.layers.map(\.source.title).joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "play.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.primary)
                    .frame(width: 34, height: 34)
                    .background(DriftTheme.secondarySurface, in: Circle())
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 72)
            .background(DriftTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(DriftTheme.hairline)
                    .allowsHitTesting(false)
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
        .accessibilityAddTraits(.isButton)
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

private struct SceneThumbnail: View {
    let isActive: Bool

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    DriftTheme.pink.opacity(0.78),
                    DriftTheme.sage.opacity(0.70),
                    DriftTheme.amber.opacity(0.68)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(.white.opacity(0.32))
                .frame(width: 28, height: 28)
                .blur(radius: 7)
                .offset(x: -9, y: -8)

            HStack(spacing: 2.5) {
                ForEach([7.0, 14.0, 20.0, 13.0, 7.0], id: \.self) { height in
                    Capsule()
                        .fill(.white.opacity(0.86))
                        .frame(width: 2.5, height: height)
                        .scaleEffect(y: isActive ? 1 : 0.84)
                }
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(.white.opacity(0.28))
        }
        .accessibilityHidden(true)
    }
}
