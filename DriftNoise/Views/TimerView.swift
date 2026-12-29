import SwiftUI

enum TimerSchedule {
    static func effectiveFadeMinutes(_ fadeMinutes: Int, durationSeconds: TimeInterval) -> Int {
        guard durationSeconds.isFinite else { return max(0, fadeMinutes) }
        let availableMinutes = max(1, Int(ceil(max(0, durationSeconds) / 60)))
        return min(max(0, fadeMinutes), availableMinutes)
    }

    static func normalizedMinutes(_ value: Double) -> Int {
        max(1, Int(value.rounded()))
    }

    static func nextOccurrence(
        of selectedTime: Date,
        after now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Date {
        let time = calendar.dateComponents([.hour, .minute], from: selectedTime)
        return calendar.nextDate(
            after: now,
            matching: DateComponents(hour: time.hour, minute: time.minute),
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first,
            direction: .forward
        ) ?? now.addingTimeInterval(60)
    }
}

struct TimerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale
    @EnvironmentObject private var purchases: PurchaseManager
    @ScaledMetric(relativeTo: .largeTitle) private var displaySize: CGFloat = 56
    @State private var timerMode: TimerMode = .duration
    @State private var duration: DurationChoice = .minutes(60)
    @State private var customMinutes = 120.0
    @State private var endTime = Date().addingTimeInterval(60 * 60)
    @State private var fade = 5

    private let durations: [DurationChoice] = [.minutes(20), .minutes(45), .minutes(60), .minutes(90), .endOfDay, .custom]
    private let fadeOptions = [1, 5, 10, 20]

    var body: some View {
        VStack(spacing: 0) {
            DriftEditorHeader(title: "Timer", closeLabel: "Done") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if model.sleepTimer.isActive {
                        activeTimerCard
                    }

                    TimelineView(.everyMinute) { _ in
                        timerSummary
                    }

                    Picker(AppLocalization.string("Timer mode"), selection: $timerMode) {
                        Text(AppLocalization.string("Duration")).tag(TimerMode.duration)
                        Text(AppLocalization.string("End time")).tag(TimerMode.endTime)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("timer.mode")

                    if timerMode == .duration {
                        durationPicker
                    } else {
                        DatePicker(
                            AppLocalization.string("Stop playback at"),
                            selection: $endTime,
                            displayedComponents: .hourAndMinute
                        )
                        .datePickerStyle(.compact)
                        .accessibilityIdentifier("timer.endTime")
                        .padding(14)
                        .background(DriftTheme.secondarySurface, in: RoundedRectangle(cornerRadius: 16))
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("FADE OUT").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        LazyVGrid(columns: columns(4), spacing: 10) {
                            ForEach(fadeOptions, id: \.self) { option in
                                choiceButton(
                                    title: String(format: AppLocalization.string("%d min"), option),
                                    selected: fade == option,
                                    locked: option != 5 && !purchases.isPro
                                ) { fade = option }
                                .accessibilityIdentifier("timer.fade.\(option)")
                            }
                        }
                    }

                    currentSoundCard
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            DriftPrimaryButton(title: startTitle, disabled: !model.hasAudibleMix, action: startTimer)
                .accessibilityIdentifier("timer.start")
                .padding(.horizontal, 22)
                .padding(.top, 12)
                .padding(.bottom, 8)
        }
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity)
        .background(DriftTheme.surface.ignoresSafeArea())
        .tint(DriftTheme.accent)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("timer.screen")
    }

    private var timerSummary: some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                if !typeSize.isAccessibilitySize {
                    Image(systemName: "moon.stars")
                        .font(.title)
                        .foregroundStyle(DriftTheme.accent)
                        .accessibilityHidden(true)
                }
                Text(summaryTime)
                    .font(.headline)
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                    .accessibilityAddTraits(.isHeader)
            }
            Text(timerDescription)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("timer.description")
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
    }

    private var summaryTime: AttributedString {
        let digits: String
        let text: String
        if let durationMinutes {
            digits = String(durationMinutes)
            text = String(format: AppLocalization.string("%d min"), durationMinutes)
        } else {
            digits = model.appLanguage.shortTime(effectiveEndDate)
            text = digits
        }
        var result = AttributedString(text)
        if let range = result.range(of: digits) {
            result[range].font = .system(size: displaySize, weight: .medium, design: .rounded)
        }
        return result
    }

    private var durationPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("DURATION").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            LazyVGrid(columns: columns(3), spacing: 10) {
                ForEach(durations, id: \.self) { option in
                    choiceButton(title: option.title, selected: duration == option) {
                        duration = option
                    }
                }
            }

            if duration == .custom {
                let minutes = String(
                    format: AppLocalization.string("%d min"),
                    TimerSchedule.normalizedMinutes(customMinutes)
                )
                VStack(alignment: .leading, spacing: 4) {
                    Stepper(value: $customMinutes, in: 1...240, step: 1) {
                        Text(minutes)
                            .font(.headline)
                            .monospacedDigit()
                    }
                    .accessibilityLabel("Custom duration")
                    .accessibilityValue(minutes)
                    .accessibilityIdentifier("timer.customStepper")
                    Slider(value: $customMinutes, in: 1...240, step: 1)
                        .frame(minHeight: 44)
                        .accessibilityLabel("Custom duration")
                        .accessibilityValue(minutes)
                        .accessibilityIdentifier("timer.customMinutes")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(DriftTheme.secondarySurface, in: RoundedRectangle(cornerRadius: 16))
            }
        }
    }

    private func columns(_ defaultCount: Int) -> [GridItem] {
        let count = typeSize.isAccessibilitySize ? 1 : (typeSize >= .xxLarge ? 2 : defaultCount)
        return Array(repeating: GridItem(.flexible(), spacing: 10), count: count)
    }

    private var activeTimerCard: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 4) {
                Label("Timer active", systemImage: "timer")
                    .font(.headline)
                Text(String(format: AppLocalization.string("%@ remaining"), model.sleepTimer.remainingText))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(role: .destructive) {
                model.cancelTimer()
                dismiss()
            } label: {
                Text("Cancel")
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
        }
        .padding(14)
        .background(DriftTheme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("timer.active")
    }

    private var currentSoundCard: some View {
        HStack(spacing: 14) {
            if !typeSize.isAccessibilitySize { currentSoundArtwork }

            VStack(alignment: .leading, spacing: 3) {
                Text("Current sound")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(ListeningInfo(model: model).title)
                    .font(.headline)
                Text(AppLocalization.string(model.hasAudibleMix
                    ? (model.audio.isPlaying ? "Playing" : "Starts with timer")
                    : "Unmute or turn up a layer to hear this mix."))
                    .font(.caption)
                    .foregroundStyle(model.audio.isPlaying ? DriftTheme.symbolColor(DriftTheme.sage) : DriftTheme.subtle)
            }

            Spacer(minLength: 8)

            Button(action: model.togglePlayback) {
                Image(systemName: model.audio.isPlaying ? "pause.fill" : "play.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DriftTheme.onAccent)
                    .frame(width: 44, height: 44)
                    .background(DriftTheme.accent, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AppLocalization.string(model.audio.isPlaying ? "Pause" : "Play"))
            .accessibilityIdentifier("timer.playback")
            .disabled(!model.canTogglePlayback)
            .opacity(model.canTogglePlayback ? 1 : 0.5)
        }
        .padding(14)
        .background(DriftTheme.secondarySurface, in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("timer.currentSound")
    }

    @ViewBuilder
    private var currentSoundArtwork: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        if let ambient = model.activeAmbient {
            AmbientSceneArtwork(kind: ambient)
                .frame(width: 52, height: 52)
                .clipShape(shape)
        } else if let noise = model.layers.compactMap({ layer -> NoiseKind? in
            guard layer.isAudible, case .noise(let kind) = layer.source else { return nil }
            return kind
        }).first {
            Image(systemName: noise.symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(DriftTheme.symbolColor(noise.color))
                .frame(width: 52, height: 52)
                .background(noise.color.opacity(0.14), in: shape)
        } else {
            Image(systemName: "waveform")
                .font(.title3.weight(.semibold))
                .foregroundStyle(DriftTheme.accent)
                .frame(width: 52, height: 52)
                .background(DriftTheme.secondarySurface, in: shape)
        }
    }

    private var startTitle: String {
        if fade != 5 && !purchases.isPro { return AppLocalization.string("Unlock Pro") }
        if model.sleepTimer.isActive {
            return AppLocalization.string(model.audio.isPlaying ? "Replace timer" : "Play and replace timer")
        }
        return AppLocalization.string(model.audio.isPlaying ? "Start timer" : "Play and start timer")
    }

    private func startTimer() {
        if let durationMinutes {
            model.requestTimer(minutes: durationMinutes, fadeMinutes: fade, isPro: purchases.isPro)
        } else {
            model.requestTimer(endingAt: effectiveEndDate, fadeMinutes: fade, isPro: purchases.isPro)
        }
        if model.showPaywall {
            model.deferPaywallUntilDismissal()
            dismiss()
        }
    }

    private var timerDescription: String {
        let end = effectiveEndDate
        let endText = end.formatted(
            Date.FormatStyle(date: Calendar.autoupdatingCurrent.isDateInToday(end) ? .omitted : .abbreviated,
                             time: .shortened)
                .locale(locale)
        )
        let fadeText = String(
            format: AppLocalization.string("%d min"),
            TimerSchedule.effectiveFadeMinutes(fade, durationSeconds: end.timeIntervalSinceNow)
        )
        return String(
            format: AppLocalization.string("Ends at %@ · fades for %@"),
            endText,
            fadeText
        )
    }

    // Midnight is a clock time. Rounding up to whole minutes drifts past
    // midnight and makes "Play last" reuse the previous day's duration.
    private var effectiveEndDate: Date {
        if let durationMinutes {
            return Date().addingTimeInterval(TimeInterval(durationMinutes * 60))
        }
        if timerMode == .endTime {
            return TimerSchedule.nextOccurrence(of: endTime)
        }
        let calendar = Calendar.autoupdatingCurrent
        return calendar.dateInterval(of: .day, for: .now)?.end
            ?? TimerSchedule.nextOccurrence(of: calendar.startOfDay(for: .now))
    }

    private var durationMinutes: Int? {
        guard timerMode == .duration else { return nil }
        switch duration {
        case .minutes(let value): return value
        case .custom: return TimerSchedule.normalizedMinutes(customMinutes)
        case .endOfDay: return nil
        }
    }

    private enum TimerMode: Hashable {
        case duration
        case endTime
    }

    private enum DurationChoice: Hashable {
        case minutes(Int)
        case endOfDay
        case custom

        var title: String {
            switch self {
            case .minutes(let value): String(format: AppLocalization.string("%d min"), value)
            case .endOfDay: AppLocalization.string("End of day")
            case .custom: AppLocalization.string("Custom")
            }
        }
    }

    private func choiceButton(
        title: String,
        selected: Bool,
        locked: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if selected && !locked {
                    Image(systemName: "checkmark").font(.caption2.bold())
                }
                Text(title)
                    .minimumScaleFactor(0.82)
                if locked {
                    Image(systemName: "lock.fill").font(.caption2.bold())
                }
            }
            .font(.subheadline.weight(selected ? .semibold : .medium))
            .padding(.vertical, 8)
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(selected ? DriftTheme.onAccent : Color.primary)
            .background(
                selected ? DriftTheme.accent : DriftTheme.secondarySurface,
                in: RoundedRectangle(cornerRadius: 15, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(locked ? AppLocalization.string("PRO") : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
