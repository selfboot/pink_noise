import SwiftData
import SwiftUI

struct DriftEditorHeader: View {
    let title: LocalizedStringKey
    let closeLabel: LocalizedStringKey
    let onClose: () -> Void

    var body: some View {
        HStack {
            Text(title)
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .background(DriftTheme.secondarySurface, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(closeLabel))
        }
        .padding(.horizontal, 22)
        .padding(.top, 22)
        .padding(.bottom, 8)
    }
}

struct StudioView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var purchases: PurchaseManager
    @State private var layers: [SoundLayer] = []
    @State private var showNamePrompt = false
    @State private var removedLayer: RemovedLayer?
    @State private var originalSnapshot: StudioEditingSnapshot?

    var body: some View {
        VStack(spacing: 0) {
            DriftEditorHeader(title: "Studio", closeLabel: "Cancel", onClose: cancelChanges)
            ScrollViewReader { proxy in
                ScrollView {
                    mixControls.id("studio.mix")
                }
                .scrollIndicators(.hidden)
                .onChange(of: layers.map(\.id)) { before, after in
                    // Keep insertions and undo in view without scrolling during edits.
                    guard !before.isEmpty,
                          before.starts(with: after) || after.starts(with: before) else { return }
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        proxy.scrollTo("studio.mix", anchor: .bottom)
                    }
                }
            }
            playbackBar
        }
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity)
        .background(DriftTheme.surface.ignoresSafeArea())
        .tint(DriftTheme.accent)
        .sceneSaveDialog(isPresented: $showNamePrompt, studioSnapshot: originalSnapshot)
        .onAppear {
            let snapshot = model.studioSnapshot()
            originalSnapshot = snapshot
            layers = snapshot.layers
        }
        .onChange(of: model.layers) { _, updated in
            if layers != updated { layers = updated }
        }
        .onDisappear { model.flushPendingMixPersistence() }
        .interactiveDismissDisabled(layers.isEmpty)
        .presentationDragIndicator(.visible)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("studio.screen")
    }

    private var mixHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(ListeningInfo(model: model).title)
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
                Spacer()
                Button { showNamePrompt = true } label: {
                    Image(systemName: model.activeSceneIdentifier == nil ? "heart" : "heart.fill")
                        .font(.title3.weight(.medium))
                        .foregroundStyle(DriftTheme.accent)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Save")
                .disabled(layers.isEmpty)
                .opacity(layers.isEmpty ? 0.45 : 1)
            }
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Master volume").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(model.audio.masterVolume, format: .percent.precision(.fractionLength(0)))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                DriftMasterVolumeSlider(identifier: "studio.masterVolume", compact: true)
            }
        }
    }

    private var mixControls: some View {
        VStack(spacing: 14) {
            mixHeader

            HStack(alignment: .firstTextBaseline) {
                Text(activeLayerSummary)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("studio.activeLayers")
                Spacer()
                Text("\(layers.count) / \(SoundSceneSafety.maximumLayerCount(isPro: purchases.isPro))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
            if !layers.isEmpty {
                layerEditors
            }
            if let removedLayer {
                HStack {
                    Text("Layer removed").font(.caption)
                    Spacer()
                    Button {
                        if model.insertLayer(
                            removedLayer.layer,
                            at: removedLayer.index,
                            isPro: purchases.isPro
                        ) {
                            layers = model.layers
                            self.removedLayer = nil
                        } else if model.showPaywall {
                            presentPaywallAfterDismiss()
                        }
                    } label: {
                        Text("Undo")
                            .font(.subheadline.weight(.semibold))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(layers.count >= SoundSceneSafety.maximumLayerCount(isPro: purchases.isPro))
                }
                .padding(.horizontal, 12)
                .background(DriftTheme.secondarySurface, in: RoundedRectangle(cornerRadius: 14))
            }

            if layers.count < 3 {
                Button {
                    if layers.count >= 2 && !purchases.isPro {
                        model.requestThirdLayer(.ambient(.ocean), isPro: false)
                        presentPaywallAfterDismiss()
                    } else {
                        if model.insertLayer(
                            .calibrated(source: suggestedSource, volumeScale: 0.62),
                            isPro: purchases.isPro
                        ) {
                            layers = model.layers
                        }
                    }
                } label: {
                    Label(
                        layers.count >= 2 && !purchases.isPro
                            ? AppLocalization.string("Add third layer · Pro")
                            : AppLocalization.string("Add layer"),
                        systemImage: "plus"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DriftTheme.accent)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(DriftTheme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
            }

            DriftSoundCharacterControls(
                identifierPrefix: "studio",
                onLocked: presentPaywallAfterDismiss
            )
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 8)
    }

    private var layerEditors: some View {
        VStack(spacing: 0) {
            ForEach($layers) { $layer in
                if layer.id != layers.first?.id { Divider() }
                LayerEditorCard(
                    layer: $layer,
                    ordinal: (layers.firstIndex(where: { $0.id == layer.id }) ?? 0) + 1,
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
                        layers = model.updateLayers(layers, isPro: purchases.isPro)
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
        }
        .padding(.horizontal, 12)
        .background(DriftTheme.secondarySurface, in: RoundedRectangle(cornerRadius: 20))
    }

    private var playbackBar: some View {
        let canTogglePlayback = model.audio.isPlaying || activeLayerCount > 0
        return HStack(spacing: 12) {
            PlayButton(isPlaying: model.audio.isPlaying, size: 56, secondary: true, action: model.togglePlayback)
                .disabled(!canTogglePlayback)
                .opacity(canTogglePlayback ? 1 : 0.5)
            DriftPrimaryButton(title: AppLocalization.string("Done"), disabled: layers.isEmpty) {
                dismiss()
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private func sync() {
        let normalized = model.updateLayers(layers, isPro: purchases.isPro)
        if normalized != layers { layers = normalized }
    }

    private var activeLayerCount: Int {
        layers.filter(\.isAudible).count
    }

    private var activeLayerSummary: String {
        switch activeLayerCount {
        case 0 where !layers.isEmpty: AppLocalization.string("Unmute or turn up a layer to hear this mix.")
        case 1: AppLocalization.string("1 active layer")
        default: String(format: AppLocalization.string("%d active layers"), activeLayerCount)
        }
    }

    private var suggestedSource: SoundSource {
        let candidates: [SoundSource] = [.ambient(.ocean), .ambient(.rain), .noise(.pink), .noise(.brown)]
        return candidates.first { candidate in
            (purchases.isPro || !candidate.isPro) && !layers.contains { $0.source == candidate }
        } ?? .noise(.white)
    }

    private func presentPaywallAfterDismiss() {
        model.deferPaywallUntilDismissal()
        dismiss()
    }

    private func cancelChanges() {
        if let originalSnapshot {
            model.restoreStudioSnapshot(originalSnapshot, isPro: purchases.isPro)
        }
        dismiss()
    }
}

// Both entry points save the same live mix, including fully muted scenes.
// Studio owns a sheet to dismiss; a save from Listen should stay on Listen.
extension View {
    func sceneSaveDialog(
        isPresented: Binding<Bool>,
        studioSnapshot: StudioEditingSnapshot? = nil
    ) -> some View {
        modifier(SceneSaveDialog(isPresented: isPresented, studioSnapshot: studioSnapshot))
    }
}

private struct SceneSaveDialog: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var purchases: PurchaseManager
    @Query(sort: \SceneRecord.updatedAt, order: .reverse) private var scenes: [SceneRecord]
    @Binding var isPresented: Bool
    let studioSnapshot: StudioEditingSnapshot?
    @State private var sceneName = ""
    @State private var promptSnapshot: StudioEditingSnapshot?
    @State private var saveFailed = false

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented) { _, visible in
                if visible {
                    sceneName = activeScene?.name ?? ""
                    promptSnapshot = studioSnapshot ?? model.studioSnapshot()
                } else {
                    promptSnapshot = nil
                }
            }
            .alert("Save scene", isPresented: $isPresented, presenting: promptSnapshot) { snapshot in
                TextField(generatedSceneName, text: $sceneName)
                    .accessibilityLabel("Scene name")
                Button("Cancel", role: .cancel) {}
                if let activeScene {
                    Button("Update") { saveScene(snapshot, overwriting: activeScene) }
                }
                if purchases.isPro || scenes.isEmpty {
                    Button("Save as New") { saveScene(snapshot, overwriting: nil) }
                } else if activeScene == nil, let existing = scenes.first {
                    Button("Replace Free Scene") { saveScene(snapshot, overwriting: existing) }
                    Button("Unlock Pro") { unlock() }
                } else {
                    Button("Unlock Pro") { unlock() }
                }
            } message: { _ in
                Text(
                    purchases.isPro
                        ? "Save this mix as a new scene or update the current one."
                        : "The free version keeps one scene. Update or replace it, or unlock unlimited scenes."
                )
            }
            .alert("The scene could not be saved. Please try again.", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            }
    }

    private func unlock() {
        if studioSnapshot != nil {
            model.deferPaywallUntilDismissal()
            dismiss()
        } else {
            model.showPaywall = true
        }
    }

    private var activeScene: SceneRecord? {
        guard let id = model.activeSceneIdentifier else { return nil }
        return scenes.first(where: { $0.id == id })
    }

    private func saveScene(_ snapshot: StudioEditingSnapshot, overwriting scene: SceneRecord?) {
        // A shortcut can replace the mix while this alert is dismissing.
        guard model.isCurrentStudioSnapshot(snapshot), !model.layers.isEmpty else { return }
        let layers = model.updateLayers(model.layers, isPro: purchases.isPro)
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
            saveFailed = true
            return
        }
        model.flushPendingMixPersistence()
        model.markSceneActive(id: savedScene.id, name: savedScene.name)
        model.toastMessage = String(format: AppLocalization.string("Saved %@"), name)
        model.notifySuccess()
        if studioSnapshot != nil { dismiss() }
    }

    private var generatedSceneName: String {
        let available = model.layers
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
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale
    @Binding var layer: SoundLayer
    let ordinal: Int
    let advancedControlsUnlocked: Bool
    let onRemove: () -> Void
    let onChanged: () -> Void
    let onReplace: (SoundSource) -> Void
    let onUnlockAdvanced: () -> Void

    @State private var expanded = false

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 0))

        VStack(alignment: .leading, spacing: 0) {
            layout {
                sourcePicker
                HStack(spacing: 0) {
                    Button {
                        layer.isMuted.toggle()
                        onChanged()
                    } label: {
                        Image(systemName: layer.isMuted ? "speaker.slash.fill" : "speaker.wave.2")
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .foregroundStyle(layer.isMuted ? DriftTheme.symbolColor(DriftTheme.amber) : Color.secondary)
                    .accessibilityLabel(AppLocalization.string(layer.isMuted ? "Unmute layer" : "Mute layer"))
                    .accessibilityValue(accessibilitySource)
                    .accessibilityIdentifier("studio.layer.\(ordinal).mute")
                    Button(role: .destructive, action: onRemove) {
                        Image(systemName: "minus.circle")
                            .frame(minWidth: 44, minHeight: 44)
                            .foregroundStyle(.secondary)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(
                        String(format: AppLocalization.string("Remove %@"), layer.source.title)
                    )
                }
            }
            layout {
                advancedButton
                slider(AppLocalization.string("Volume"), value: $layer.volume, display: volumeText)
                Text(volumeText)
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44, alignment: .trailing)
                    .accessibilityHidden(true)
            }
            if expanded && advancedControlsUnlocked {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tone, warmth & width")
                        .font(.subheadline.weight(.semibold))
                        .padding(.bottom, 4)
                    parameter(AppLocalization.string("Tone"), value: $layer.tone, description: toneLabel)
                    parameter(AppLocalization.string("Warmth"), value: $layer.warmth)
                    parameter(AppLocalization.string("Width"), value: $layer.width)
                }
                .padding(.vertical, 10)
            }
        }
        .padding(.vertical, 4)
    }

    private var volumeText: String {
        layer.volume.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    private var advancedButton: some View {
        Button {
            if advancedControlsUnlocked { expanded.toggle() }
            else { onUnlockAdvanced() }
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.body.weight(.medium))
                .foregroundStyle(expanded || !advancedControlsUnlocked ? DriftTheme.accent : Color.secondary)
                .overlay(alignment: .topTrailing) {
                    if !advancedControlsUnlocked {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(DriftTheme.accent)
                            .padding(2)
                            .background(DriftTheme.secondarySurface, in: Circle())
                            .offset(x: 8, y: -6)
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Tone, warmth & width")
        .accessibilityValue(accessibilitySource)
        .accessibilityHint(advancedControlsUnlocked ? "" : AppLocalization.string("Unlock Drift Pro to adjust this parameter"))
        .accessibilityAddTraits(expanded ? .isSelected : [])
    }

    private var sourcePicker: some View {
        Menu {
            Section("Noise colors") {
                ForEach(NoiseKind.allCases) { sourceOption(.noise($0)) }
            }
            Section("Nature") {
                ForEach(AmbientKind.libraryKinds(in: .nature)) { sourceOption(.ambient($0)) }
            }
            Section("Places") {
                ForEach(AmbientKind.libraryKinds(in: .places)) { sourceOption(.ambient($0)) }
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: layer.source.symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(DriftTheme.symbolColor(sourceColor))
                    .frame(width: 40, height: 40)
                    .background(sourceColor.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(layer.source.title)
                        .font(.body.weight(.semibold))
                    if layer.isMuted || layer.source.isUnavailable {
                        Text(layer.source.isUnavailable ? sourceDetail : AppLocalization.string("Muted"))
                            .font(.caption)
                            .foregroundStyle(DriftTheme.symbolColor(DriftTheme.amber))
                    }
                }
                .multilineTextAlignment(.leading)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(minHeight: 44)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilitySource)
        .accessibilityHint(sourceDetail)
        .accessibilityIdentifier("studio.layer.\(ordinal).source")
    }

    private func sourceOption(_ source: SoundSource) -> some View {
        let title = source.isPro && !advancedControlsUnlocked
            ? "\(source.title) · \(AppLocalization.string("PRO"))" : source.title
        return Button {
            if layer.source != source { onReplace(source) }
        } label: {
            Label(title, systemImage: layer.source == source ? "checkmark" : source.symbol)
        }
    }

    private var sourceColor: Color {
        switch layer.source {
        case .noise(let kind): kind.color
        case .ambient(let kind): kind.accentColor
        case .unavailable: DriftTheme.amber
        }
    }

    private var accessibilitySource: String {
        "\(String(format: AppLocalization.string("Layer %d"), ordinal)), \(layer.source.title)"
    }

    private var sourceDetail: String {
        switch layer.source {
        case .noise(let kind): kind.subtitle
        case .ambient(let kind): kind.subtitle
        case .unavailable(let identifier):
            String(format: AppLocalization.string("Missing source: %@"), identifier)
        }
    }

    private var toneLabel: String {
        layer.tone < 0.38
            ? AppLocalization.string("Deep")
            : layer.tone > 0.62 ? AppLocalization.string("Bright") : AppLocalization.string("Balanced")
    }

    private func parameter(
        _ title: String,
        value: Binding<Double>,
        description: String? = nil
    ) -> some View {
        let percentage = value.wrappedValue.formatted(.percent.precision(.fractionLength(0)).locale(locale))
        let display = description.map { "\($0) · \(percentage)" } ?? percentage
        return VStack(spacing: 0) {
            HStack {
                Text(title).foregroundStyle(.secondary)
                Spacer()
                Text(display).fontWeight(.medium).monospacedDigit()
            }
            .font(.caption)
            .accessibilityHidden(true)
            slider(title, value: value, display: display)
        }
    }

    private func slider(_ title: String, value: Binding<Double>, display: String) -> some View {
        let liveValue = Binding(
            get: { value.wrappedValue },
            set: {
                value.wrappedValue = $0
                onChanged()
            }
        )
        return Slider(value: liveValue, in: 0...1)
            .tint(layer.isMuted ? DriftTheme.subtle : DriftTheme.symbolColor(sourceColor))
            .frame(minHeight: 44)
            .accessibilityLabel("\(accessibilitySource), \(title)")
            .accessibilityValue(display)
    }
}
