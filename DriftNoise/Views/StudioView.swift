import SwiftData
import SwiftUI

struct StudioView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var purchases: PurchaseManager
    @Query(sort: \SceneRecord.updatedAt, order: .reverse) private var scenes: [SceneRecord]
    @State private var layers: [SoundLayer] = []
    @State private var sceneName = AppLocalization.string("Pink Rain")
    @State private var showNamePrompt = false
    @State private var removedLayer: RemovedLayer?
    @State private var originalLayers: [SoundLayer] = []
    @State private var originalMasterVolume = 0.78
    @State private var originalWasPlaying = false

    var body: some View {
        let percentage = model.audio.masterVolume.formatted(.percent.precision(.fractionLength(0)).locale(locale))
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HStack(spacing: 14) {
                        FrequencyOrb(isPlaying: model.audio.isPlaying, size: 86)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("MASTER VOLUME")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(percentage)
                                .font(.title.bold())
                            Text(
                                activeLayerCount == 1
                                    ? AppLocalization.string("1 active layer")
                                    : String(
                                        format: AppLocalization.string("%d active layers"),
                                        activeLayerCount
                                    )
                            )
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.bottom, 4)

                    Slider(value: Binding(
                        get: { model.audio.masterVolume },
                        set: { model.audio.masterVolume = $0 }
                    ), in: 0.2...1)
                    .accessibilityLabel("Master volume")
                    .accessibilityValue(percentage)

                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            Text(AppLocalization.string("SOUND CHARACTER"))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if !purchases.isPro {
                                Label("PRO", systemImage: "lock.fill")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(DriftTheme.violet)
                            }
                        }
                        HStack(spacing: 8) {
                            ForEach(SoundCharacterPreset.allCases) { preset in
                                Button {
                                    guard purchases.isPro else {
                                        presentPaywallAfterDismiss()
                                        return
                                    }
                                    model.applySoundCharacter(preset)
                                    layers = model.layers
                                } label: {
                                    VStack(spacing: 5) {
                                        Image(systemName: preset.symbol)
                                            .font(.system(size: 15, weight: .semibold))
                                        Text(preset.title)
                                            .font(.caption2.weight(.semibold))
                                    }
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 52)
                                    .background(
                                        DriftTheme.secondarySurface,
                                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    )
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .stroke(DriftTheme.hairline)
                                    }
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("studio.character.\(preset.rawValue)")
                            }
                        }
                    }

                    ForEach($layers) { $layer in
                        LayerEditorCard(
                            layer: $layer,
                            advancedControlsUnlocked: purchases.isPro
                        ) {
                            if let index = layers.firstIndex(where: { $0.id == layer.id }) {
                                removedLayer = RemovedLayer(layer: layers[index], index: index)
                                layers.remove(at: index)
                            }
                            if layers.isEmpty { model.audio.pause() }
                            sync()
                        } onChanged: {
                            sync()
                        } onReplace: { source in
                            if source.isPro && !purchases.isPro {
                                model.updateLayers(layers)
                                model.requestReplacement(
                                    layerID: layer.id,
                                    source: source,
                                    isPro: false
                                )
                                presentPaywallAfterDismiss()
                            } else {
                                layer.replaceSourceWithCalibration(source)
                                sync()
                            }
                        } onUnlockAdvanced: {
                            model.pendingPremiumAction = nil
                            presentPaywallAfterDismiss()
                        }
                    }

                    if let removedLayer {
                        HStack {
                            Text("Layer removed").font(.caption)
                            Spacer()
                            Button("Undo") {
                                let index = min(removedLayer.index, layers.count)
                                layers.insert(removedLayer.layer, at: index)
                                self.removedLayer = nil
                                sync()
                            }
                            .font(.caption.weight(.semibold))
                        }
                        .padding(12)
                        .background(DriftTheme.secondarySurface, in: RoundedRectangle(cornerRadius: 14))
                    }

                    if layers.count < 3 {
                        Button {
                            if layers.count >= 2 && !purchases.isPro {
                                model.requestThirdLayer(.ambient(.ocean), isPro: false)
                                presentPaywallAfterDismiss()
                            } else {
                                layers.append(.calibrated(source: .ambient(.ocean), volumeScale: 0.62))
                                sync()
                            }
                        } label: {
                            Label(
                                layers.count >= 2 && !purchases.isPro
                                    ? AppLocalization.string("Add third layer · Pro")
                                    : AppLocalization.string("Add layer"),
                                systemImage: "plus"
                            )
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(DriftTheme.surface.opacity(0.55), in: RoundedRectangle(cornerRadius: 17))
                            .overlay {
                                RoundedRectangle(cornerRadius: 17)
                                    .stroke(style: StrokeStyle(lineWidth: 1, dash: [4]))
                                    .foregroundStyle(DriftTheme.hairline)
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    PlayButton(isPlaying: model.audio.isPlaying, action: model.togglePlayback)
                        .padding(.vertical, 22)
                }
                .padding(18)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .driftBackground()
            .navigationTitle("Studio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { cancelChanges() }.foregroundStyle(DriftTheme.pink)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { showNamePrompt = true }.foregroundStyle(DriftTheme.pink)
                }
            }
            .alert("Save scene", isPresented: $showNamePrompt) {
                TextField("Scene name", text: $sceneName)
                Button("Cancel", role: .cancel) {}
                if let activeScene {
                    Button("Update") { saveScene(overwriting: activeScene) }
                }
                if purchases.isPro || scenes.isEmpty {
                    Button("Save as New") { saveScene(overwriting: nil) }
                } else if activeScene == nil, let existing = scenes.first {
                    Button("Replace Free Scene") { saveScene(overwriting: existing) }
                    Button("Unlock Pro") { presentPaywallAfterDismiss() }
                } else if !purchases.isPro {
                    Button("Unlock Pro") { presentPaywallAfterDismiss() }
                }
            } message: {
                Text(
                    purchases.isPro
                        ? "Save this mix as a new scene or update the current one."
                        : "The free version keeps one scene. Update or replace it, or unlock unlimited scenes."
                )
            }
            .onAppear {
                layers = model.layers
                originalLayers = model.layers
                originalMasterVolume = model.audio.masterVolume
                originalWasPlaying = model.audio.isPlaying
                sceneName = model.currentTitle
            }
        }
        .accessibilityIdentifier("studio.screen")
    }

    private func sync() {
        model.updateLayers(layers)
    }

    private var activeLayerCount: Int {
        layers.filter { !$0.isMuted }.count
    }

    private func presentPaywallAfterDismiss() {
        model.showPaywall = false
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            model.showPaywall = true
        }
    }

    private func cancelChanges() {
        model.updateLayers(originalLayers)
        model.audio.masterVolume = originalMasterVolume
        if originalWasPlaying { model.audio.play() } else { model.audio.pause() }
        dismiss()
    }

    private var activeScene: SceneRecord? {
        guard let id = model.activeSceneIdentifier else { return nil }
        return scenes.first(where: { $0.id == id })
    }

    private func saveScene(overwriting scene: SceneRecord?) {
        let trimmed = sceneName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? generatedSceneName : trimmed
        let savedScene: SceneRecord
        if let scene {
            scene.name = name
            scene.layers = layers
            scene.masterVolume = model.audio.masterVolume
            scene.updatedAt = .now
            savedScene = scene
        } else {
            let record = SceneRecord(
                name: name,
                layers: layers,
                masterVolume: model.audio.masterVolume
            )
            context.insert(record)
            savedScene = record
        }
        do {
            try context.save()
        } catch {
            let nsError = error as NSError
            DiagnosticLog.shared.record(
                "scene.save_failed action=studio domain=\(nsError.domain) code=\(nsError.code)"
            )
            context.rollback()
            model.toastMessage = AppLocalization.string("The scene could not be saved. Please try again.")
            return
        }
        model.updateLayers(layers)
        model.markSceneActive(id: savedScene.id, name: savedScene.name)
        model.toastMessage = String(format: AppLocalization.string("Saved %@"), name)
        model.notifySuccess()
        dismiss()
    }

    private var generatedSceneName: String {
        let available = layers
            .filter { !$0.source.isUnavailable }
            .map(\.source.title)
        return available.isEmpty
            ? AppLocalization.string("My Quiet")
            : available.joined(separator: " · ")
    }
}

private struct RemovedLayer {
    let layer: SoundLayer
    let index: Int
}

private struct LayerEditorCard: View {
    @Environment(\.locale) private var locale
    @Binding var layer: SoundLayer
    let advancedControlsUnlocked: Bool
    let onRemove: () -> Void
    let onChanged: () -> Void
    let onReplace: (SoundSource) -> Void
    let onUnlockAdvanced: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 11) {
                Menu {
                    Section("Noise colors") {
                        ForEach(NoiseKind.allCases) { kind in
                            Button { onReplace(.noise(kind)) } label: {
                                Label(menuTitle(kind.displayName, isPro: kind.isPro), systemImage: kind.symbol)
                            }
                        }
                    }
                    Section("Nature & places") {
                        ForEach(AmbientKind.allCases) { kind in
                            Button { onReplace(.ambient(kind)) } label: {
                                Label(menuTitle(kind.name, isPro: kind.isPro), systemImage: kind.symbol)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 11) {
                        Image(systemName: layer.source.symbol)
                            .foregroundStyle(sourceColor)
                            .frame(width: 40, height: 40)
                            .background(sourceColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(layer.source.title).font(.headline)
                            Text(sourceDetail).font(.caption).foregroundStyle(.secondary)
                        }
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                Spacer()
                Button {
                    layer.isMuted.toggle()
                    onChanged()
                } label: {
                    Image(systemName: layer.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                }
                .foregroundStyle(layer.isMuted ? DriftTheme.amber : Color.secondary)
                .accessibilityLabel(AppLocalization.string(layer.isMuted ? "Unmute layer" : "Mute layer"))
                Button(role: .destructive, action: onRemove) {
                    Image(systemName: "minus.circle")
                }
                .accessibilityLabel(
                    String(format: AppLocalization.string("Remove %@"), layer.source.title)
                )
            }

            parameter(AppLocalization.string("Volume"), value: $layer.volume, display: percentage(layer.volume))
            parameter(
                AppLocalization.string("Tone"),
                value: $layer.tone,
                display: toneLabel,
                locked: !advancedControlsUnlocked
            )
            parameter(
                AppLocalization.string("Warmth"),
                value: $layer.warmth,
                display: percentage(layer.warmth),
                locked: !advancedControlsUnlocked
            )
            parameter(
                AppLocalization.string("Width"),
                value: $layer.width,
                display: percentage(layer.width),
                locked: !advancedControlsUnlocked
            )
        }
        .padding(15)
        .background(DriftTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(DriftTheme.hairline))
    }

    private func percentage(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    private var sourceColor: Color {
        switch layer.source {
        case .noise(let kind): kind.color
        case .ambient: DriftTheme.sage
        case .unavailable: DriftTheme.amber
        }
    }

    private var sourceDetail: String {
        switch layer.source {
        case .noise(let kind): kind.subtitle
        case .ambient: AppLocalization.string("Environment · Field recording")
        case .unavailable(let identifier):
            String(format: AppLocalization.string("Missing source: %@"), identifier)
        }
    }

    private var toneLabel: String {
        layer.tone < 0.38
            ? AppLocalization.string("Deep")
            : layer.tone > 0.62 ? AppLocalization.string("Bright") : AppLocalization.string("Balanced")
    }

    private func menuTitle(_ title: String, isPro: Bool) -> String {
        isPro ? "\(title) · \(AppLocalization.string("PRO"))" : title
    }

    @ViewBuilder
    private func parameter(
        _ title: String,
        value: Binding<Double>,
        display: String,
        locked: Bool = false
    ) -> some View {
        if locked {
            Button(action: onUnlockAdvanced) {
                HStack {
                    Text(title).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Label("PRO", systemImage: "lock.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(DriftTheme.violet)
                }
                .frame(minHeight: 38)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Unlock Drift Pro to adjust this parameter")
        } else {
        VStack(spacing: 5) {
            HStack {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(display).font(.caption.weight(.medium))
            }
            Slider(value: value, in: 0...1) { editing in
                if !editing { onChanged() }
            }
            .onChange(of: value.wrappedValue) { _, _ in onChanged() }
        }
        }
    }
}
