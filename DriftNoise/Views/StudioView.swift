import SwiftData
import SwiftUI

struct DriftEditorHeader: View {
    let title: LocalizedStringKey
    let closeLabel: LocalizedStringKey
    var showsCloseText = false
    let onClose: () -> Void

    var body: some View {
        HStack {
            Text(title)
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action: onClose) {
                if showsCloseText {
                    Text(closeLabel)
                        .font(.body.weight(.medium))
                        .foregroundStyle(DriftTheme.accent)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                } else {
                    Image(systemName: "xmark")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 44)
                        .background(DriftTheme.secondarySurface, in: Circle())
                }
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
    @State private var confirmingDismissal = false
    @State private var picker: LayerPickerTarget?
    @State private var pendingChoice: (target: LayerPickerTarget, source: SoundSource)?

    private var hasChanges: Bool {
        guard let originalSnapshot, model.isCurrentStudioSnapshot(originalSnapshot) else { return false }
        return originalSnapshot.layers != layers || originalSnapshot.masterVolume != model.audio.masterVolume
    }

    var body: some View {
        VStack(spacing: 0) {
            DriftEditorHeader(title: "Studio", closeLabel: "Cancel", showsCloseText: true, onClose: cancelChanges)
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
        .driftBackground()
        .sceneSaveDialog(isPresented: $showNamePrompt, studioSnapshot: originalSnapshot)
        .sheet(item: $picker, onDismiss: applySourceChoice) { target in
            StudioSourcePicker(target: target) { pendingChoice = (target, $0) }
        }
        .onAppear {
            guard originalSnapshot == nil else { return }
            let snapshot = model.studioSnapshot()
            originalSnapshot = snapshot
            layers = snapshot.layers
        }
        .onChange(of: model.layers) { _, updated in
            if layers != updated { layers = updated }
        }
        .onDisappear { model.flushPendingMixPersistence() }
        .interactiveDismissDisabled(hasChanges || layers.isEmpty)
        .background {
            if hasChanges || layers.isEmpty {
                StudioDismissObserver { confirmingDismissal = true }
            }
        }
        .confirmationDialog("Keep your mix changes?", isPresented: $confirmingDismissal, titleVisibility: .visible) {
            if !layers.isEmpty {
                Button("Keep Changes") { dismiss() }
            }
            Button("Discard Changes", role: .destructive, action: cancelChanges)
            Button("Keep Editing", role: .cancel) {}
        }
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
                        .foregroundStyle(DriftTheme.subtle)
                        .accessibilityHidden(true)
                }
                DriftMasterVolumeSlider(identifier: "studio.masterVolume", compact: true)
            }
        }
    }

    private var mixControls: some View {
        VStack(spacing: 12) {
            mixHeader

            HStack(alignment: .firstTextBaseline) {
                Text(activeLayerSummary)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(DriftTheme.subtle)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("studio.activeLayers")
                Spacer()
                Text("\(layers.count) / \(SoundSceneSafety.maximumLayerCount(isPro: purchases.isPro))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(DriftTheme.subtle)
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
                    picker = LayerPickerTarget(layer: nil)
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
                .accessibilityIdentifier("studio.add")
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
        VStack(spacing: 10) {
            ForEach($layers) { $layer in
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
                } onReplace: {
                    picker = LayerPickerTarget(layer: layer)
                } onUnlockAdvanced: {
                    model.pendingPremiumAction = nil
                    presentPaywallAfterDismiss()
                }
            }
        }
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
        .driftPlaybackFooter()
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

    // Dismiss the picker before any paywall transition. An external scene change
    // can dismiss both sheets while a choice is still waiting to be applied.
    private func applySourceChoice() {
        guard let choice = pendingChoice else { return }
        pendingChoice = nil
        guard let originalSnapshot, model.isCurrentStudioSnapshot(originalSnapshot), model.showStudio else { return }
        let source = choice.source
        model.stopPreview()
        if let layer = choice.target.layer {
            guard let index = model.layers.firstIndex(where: { $0.id == layer.id }),
                  model.layers[index].source != source else { return }
            model.requestReplacement(layerID: layer.id, source: source, isPro: purchases.isPro)
        } else if model.layers.isEmpty && source.isPro && !purchases.isPro {
            model.requestFirstLayerUnlock(source, original: originalSnapshot)
        } else {
            model.insertLayer(.calibrated(source: source, volumeScale: 0.62), isPro: purchases.isPro)
        }
        layers = model.layers
        if model.showPaywall { presentPaywallAfterDismiss() }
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
    let onReplace: () -> Void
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
                    .foregroundStyle(layer.isMuted ? DriftTheme.symbolColor(DriftTheme.amber) : DriftTheme.subtle)
                    .accessibilityLabel(AppLocalization.string(layer.isMuted ? "Unmute layer" : "Mute layer"))
                    .accessibilityValue(accessibilitySource)
                    .accessibilityIdentifier("studio.layer.\(ordinal).mute")
                    Button(role: .destructive, action: onRemove) {
                        Image(systemName: "minus.circle")
                            .frame(minWidth: 44, minHeight: 44)
                            .foregroundStyle(DriftTheme.subtle)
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
                    .foregroundStyle(DriftTheme.subtle)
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
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 4)
        .driftPanel(radius: 20, tint: layer.isMuted ? .clear : sourceColor)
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
                .foregroundStyle(expanded || !advancedControlsUnlocked ? DriftTheme.accent : DriftTheme.subtle)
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
        Button(action: onReplace) {
            HStack(spacing: 10) {
                SoundThumbnail(source: layer.source, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(layer.source.title)
                        .font(.body.weight(.semibold))
                    if layer.source.isUnavailable {
                        Text(layer.source.studioDetail)
                            .font(.caption)
                            .foregroundStyle(DriftTheme.subtle)
                    }
                    HStack(spacing: 4) {
                        if layer.isMuted {
                            Text("Muted")
                                .foregroundStyle(DriftTheme.symbolColor(DriftTheme.amber))
                        }
                        Text("Change")
                        Image(systemName: "chevron.forward")
                            .font(.caption2.weight(.semibold))
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(DriftTheme.accent)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(minHeight: 44)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilitySource)
        .accessibilityHint(layer.source.isUnavailable ? layer.source.studioDetail : AppLocalization.string("Change sound"))
        .accessibilityIdentifier("studio.layer.\(ordinal).source")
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
                Text(title).foregroundStyle(DriftTheme.subtle)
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
            .driftSliderTrack()
            .frame(minHeight: 44)
            .accessibilityLabel("\(accessibilitySource), \(title)")
            .accessibilityValue(display)
    }
}

private struct LayerPickerTarget: Identifiable {
    let id = UUID()
    let layer: SoundLayer?
}

private extension SoundSource {
    var studioDetail: String {
        switch self {
        case .noise(let kind): kind.subtitle
        case .ambient(let kind): kind.subtitle
        case .unavailable(let identifier):
            String(format: AppLocalization.string("Missing source: %@"), identifier)
        }
    }
}

private struct StudioSourcePicker: View {
    @Environment(AppModel.self) private var model
    @EnvironmentObject private var purchases: PurchaseManager
    @Environment(\.dismiss) private var dismiss
    let target: LayerPickerTarget
    let onConfirm: (SoundSource) -> Void
    @State private var category: SoundLibrarySection = .all
    @State private var selection: SoundSource?

    private var current: SoundSource? { target.layer?.source }
    private var requiresThirdLayer: Bool { target.layer == nil && model.layers.count >= 2 }
    private var actionTitle: String {
        if !purchases.isPro && (requiresThirdLayer || selection?.isPro == true) {
            return AppLocalization.string("Unlock Pro")
        }
        return AppLocalization.string(target.layer == nil ? "Add layer" : "Change sound")
    }

    var body: some View {
        VStack(spacing: 0) {
            DriftEditorHeader(
                title: target.layer == nil ? "Add layer" : "Change sound",
                closeLabel: "Cancel", showsCloseText: true
            ) { dismiss() }
            SoundLibraryJumpBar(selection: category, identifierPrefix: "studio.picker") { category = $0 }
                .padding(.horizontal, 20)
            ScrollView {
                LazyVStack(spacing: 16) {
                    if category == .all || category == .noise {
                        group("Noise colors", sources: NoiseKind.allCases.map(SoundSource.noise))
                    }
                    if category == .all || category == .nature {
                        group("Nature", sources: AmbientKind.libraryKinds(in: .nature).map(SoundSource.ambient))
                    }
                    if category == .all || category == .places {
                        group("Places", sources: AmbientKind.libraryKinds(in: .places).map(SoundSource.ambient))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }
            .id(category)
            footer
        }
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity)
        .driftBackground()
        .presentationDragIndicator(.visible)
        .onDisappear {
            if selection == model.previewingSource { model.stopPreview() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("studio.picker")
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if let selection {
                HStack {
                    Text(selection.title)
                        .font(.subheadline.weight(.semibold))
                    if let end = model.previewEndsAt, model.previewingSource == selection {
                        Spacer()
                        Text(timerInterval: min(Date(), end)...end, countsDown: true, showsHours: false)
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(DriftTheme.subtle)
                            .multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("studio.picker.remaining")
                        Button { model.stopPreview() } label: {
                            Image(systemName: "stop.fill")
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Stop preview")
                    }
                }
            }
            DriftPrimaryButton(title: actionTitle, disabled: selection == nil || selection == current) {
                guard let selection, selection != current else { return }
                model.stopPreview()
                onConfirm(selection)
                dismiss()
            }
            .accessibilityIdentifier("studio.picker.confirm")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .driftPlaybackFooter()
    }

    private func group(_ title: LocalizedStringKey, sources: [SoundSource]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if category == .all {
                Text(title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
            }
            ForEach(sources, id: \.self) { source in
                option(source)
            }
        }
    }

    private func option(_ source: SoundSource) -> some View {
        let selected = source == (selection ?? current)
        let previewing = model.previewingSource == source
        let locked = source.isPro && !purchases.isPro
        return HStack(spacing: 6) {
            Button {
                if model.previewingSource != source { model.stopPreview() }
                selection = source
            } label: {
                HStack(spacing: 10) {
                    SoundThumbnail(source: source, size: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(source.title)
                            .font(.body.weight(.semibold))
                        Text(source.studioDetail)
                            .font(.caption)
                            .foregroundStyle(DriftTheme.subtle)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if locked {
                        Image(systemName: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(DriftTheme.violetLabel)
                    }
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(DriftTheme.accent)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(locked ? "\(source.title) · \(AppLocalization.string("PRO"))" : source.title)
            .accessibilityValue(source.studioDetail)
            .accessibilityHint("Selects this sound")
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("studio.picker.option.\(source.sourceIdentifier)")

            Button {
                selection = source
                model.previewSource(source)
            } label: {
                Image(systemName: previewing ? "stop.fill" : "play.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(previewing ? DriftTheme.onAccent : DriftTheme.accent)
                    .frame(width: 36, height: 36)
                    .background(previewing ? DriftTheme.accent : DriftTheme.secondarySurface, in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(AppLocalization.string(previewing ? "Stop preview" : "30s preview"))
            .accessibilityValue(source.title)
            .accessibilityIdentifier("studio.picker.preview.\(source.sourceIdentifier)")
        }
        .buttonStyle(.plain)
        .padding(.leading, 11)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .driftPanel(radius: 18, tint: selected ? DriftTheme.accent : .clear)
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(DriftTheme.accent, lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
    }
}

// On iOS 17–26 interactiveDismissDisabled prevents a swipe but doesn't expose
// the attempt. Observe this sheet only while dirty and give back its delegate
// as soon as the edits match the original snapshot again.
private struct StudioDismissObserver: UIViewControllerRepresentable {
    let onAttempt: () -> Void

    func makeUIViewController(context: Context) -> Observer {
        Observer()
    }

    func updateUIViewController(_ controller: Observer, context: Context) {
        controller.onAttempt = onAttempt
        controller.attach()
    }

    static func dismantleUIViewController(_ controller: Observer, coordinator: ()) {
        controller.detach()
    }

    final class Observer: UIViewController, UIAdaptivePresentationControllerDelegate {
        var onAttempt: (() -> Void)?
        private weak var sheet: UIPresentationController?
        private weak var originalDelegate: UIAdaptivePresentationControllerDelegate?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            attach()
        }

        func attach() {
            guard let presentation = parent?.presentationController, presentation.delegate !== self else { return }
            sheet = presentation
            originalDelegate = presentation.delegate
            presentation.delegate = self
        }

        func detach() {
            if let sheet, sheet.delegate === self { sheet.delegate = originalDelegate }
        }

        func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool {
            false
        }

        func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
            onAttempt?()
        }
    }
}
