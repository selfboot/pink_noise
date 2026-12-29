import SwiftUI

enum TimerSchedule {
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
    @Environment(\.locale) private var locale
    @EnvironmentObject private var purchases: PurchaseManager
    @State private var timerMode: TimerMode = .duration
    @State private var durationCode = 60
    @State private var customMinutes = 120.0
    @State private var endTime = Date().addingTimeInterval(60 * 60)
    @State private var fade = 5

    private let durationCodes = [20, 45, 60, 90, -1, 0]
    private let fadeOptions = [1, 5, 10, 20]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Fade into quiet")
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                        Text(timerDescription)
                            .font(.subheadline).foregroundStyle(.secondary)
                    }

                    Picker(AppLocalization.string("Timer mode"), selection: $timerMode) {
                        Text(AppLocalization.string("Duration")).tag(TimerMode.duration)
                        Text(AppLocalization.string("End time")).tag(TimerMode.endTime)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("timer.mode")

                    if timerMode == .duration {
                        Text("DURATION").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            ForEach(durationCodes, id: \.self) { option in
                                choiceButton(
                                    title: durationTitle(option),
                                    selected: durationCode == option
                                ) {
                                    durationCode = option
                                }
                            }
                        }

                        if durationCode == 0 {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("Custom duration")
                                    Spacer()
                                    Text(String(format: AppLocalization.string("%d min"), effectiveMinutes))
                                        .foregroundStyle(.secondary)
                                }
                                Slider(value: $customMinutes, in: 1...240, step: 1)
                                    .accessibilityValue(String(format: AppLocalization.string("%d min"), effectiveMinutes))
                                    .accessibilityIdentifier("timer.customMinutes")
                            }
                            .padding(14)
                            .background(DriftTheme.surface, in: RoundedRectangle(cornerRadius: 16))
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("END TIME")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            DatePicker(
                                AppLocalization.string("Stop playback at"),
                                selection: $endTime,
                                displayedComponents: .hourAndMinute
                            )
                            .datePickerStyle(.compact)
                            .accessibilityIdentifier("timer.endTime")
                        }
                        .padding(14)
                        .background(DriftTheme.surface, in: RoundedRectangle(cornerRadius: 16))
                    }

                    Text("FADE OUT").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        ForEach(fadeOptions, id: \.self) { option in
                            choiceButton(
                                title: fadeTitle(option),
                                selected: fade == option,
                                isProOption: option != 5
                            ) { fade = option }
                        }
                    }

                    currentSoundCard

                    if model.sleepTimer.isActive {
                        HStack {
                            Image(systemName: "timer").foregroundStyle(DriftTheme.sage)
                            VStack(alignment: .leading) {
                                Text("Timer active").font(.headline)
                                Text(model.sleepTimer.remainingText).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Cancel", role: .destructive) {
                                model.cancelTimer()
                                dismiss()
                            }
                        }
                        .padding()
                        .background(DriftTheme.surface, in: RoundedRectangle(cornerRadius: 18))
                        .accessibilityIdentifier("timer.active")
                    }
                }
                .padding(18)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .safeAreaInset(edge: .bottom) {
                DriftPrimaryButton(
                    title: AppLocalization.string(
                        model.audio.isPlaying ? "Start timer" : "Play and start timer"
                    )
                ) { startTimer() }
                    .accessibilityIdentifier("timer.start")
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                    .padding(.bottom, 8)
                    .background(.ultraThinMaterial)
            }
            .driftBackground()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier("timer.screen")
    }

    private var currentSoundCard: some View {
        HStack(spacing: 14) {
            currentSoundArtwork

            VStack(alignment: .leading, spacing: 3) {
                Text("Current sound")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(model.currentTitle)
                    .font(.headline)
                    .lineLimit(1)
                Text(AppLocalization.string(
                    model.audio.isPlaying ? "Playing" : "Starts with timer"
                ))
                    .font(.caption)
                    .foregroundStyle(model.audio.isPlaying ? DriftTheme.sage : DriftTheme.subtle)
            }

            Spacer(minLength: 8)

            Image(systemName: model.audio.isPlaying ? "waveform" : "play.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(model.audio.isPlaying ? DriftTheme.sage : DriftTheme.pink)
                .frame(width: 36, height: 36)
                .background(DriftTheme.secondarySurface, in: Circle())
        }
        .padding(14)
        .background(DriftTheme.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .stroke(DriftTheme.hairline)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("timer.currentSound")
    }

    @ViewBuilder
    private var currentSoundArtwork: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        if let ambient = model.layers.compactMap({ layer -> AmbientKind? in
            guard !layer.isMuted, case .ambient(let kind) = layer.source else { return nil }
            return kind
        }).first {
            AmbientSceneArtwork(kind: ambient)
                .frame(width: 52, height: 52)
                .clipShape(shape)
        } else if let noise = model.layers.compactMap({ layer -> NoiseKind? in
            guard !layer.isMuted, case .noise(let kind) = layer.source else { return nil }
            return kind
        }).first {
            Image(systemName: noise.symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(noise.color)
                .frame(width: 52, height: 52)
                .background(noise.color.opacity(0.14), in: shape)
        } else {
            Image(systemName: "waveform")
                .font(.title3.weight(.semibold))
                .foregroundStyle(DriftTheme.pink)
                .frame(width: 52, height: 52)
                .background(DriftTheme.secondarySurface, in: shape)
        }
    }

    private func startTimer() {
        let selectedMode = timerMode
        let selectedMinutes = effectiveMinutes
        let selectedEndDate = effectiveEndDate
        let selectedFade = fade

        if fade != 5 && !purchases.isPro {
            dismiss()
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                if selectedMode == .endTime {
                    model.requestTimer(endingAt: selectedEndDate, fadeMinutes: selectedFade, isPro: false)
                } else {
                    model.requestTimer(minutes: selectedMinutes, fadeMinutes: selectedFade, isPro: false)
                }
            }
        } else if selectedMode == .endTime {
            model.requestTimer(
                endingAt: selectedEndDate,
                fadeMinutes: selectedFade,
                isPro: purchases.isPro
            )
        } else {
            model.requestTimer(
                minutes: selectedMinutes,
                fadeMinutes: selectedFade,
                isPro: purchases.isPro
            )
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
            min(fade, effectiveMinutes)
        )
        return String(
            format: AppLocalization.string("Ends at %@ · fades for %@"),
            endText,
            fadeText
        )
    }

    private var effectiveEndDate: Date {
        switch timerMode {
        case .duration:
            Date().addingTimeInterval(TimeInterval(effectiveMinutes * 60))
        case .endTime:
            TimerSchedule.nextOccurrence(of: endTime)
        }
    }

    private var effectiveMinutes: Int {
        switch durationCode {
        case -1:
            let calendar = Calendar.autoupdatingCurrent
            let startOfToday = calendar.startOfDay(for: Date())
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday)
                ?? startOfToday.addingTimeInterval(24 * 60 * 60)
            return max(1, Int(ceil(tomorrow.timeIntervalSinceNow / 60)))
        case 0:
            return TimerSchedule.normalizedMinutes(customMinutes)
        default:
            return durationCode
        }
    }

    private enum TimerMode: Hashable {
        case duration
        case endTime
    }

    private func durationTitle(_ code: Int) -> String {
        switch code {
        case -1: AppLocalization.string("End of day")
        case 0: AppLocalization.string("Custom")
        default: String(format: AppLocalization.string("%d min"), code)
        }
    }

    private func fadeTitle(_ minutes: Int) -> String {
        String(format: AppLocalization.string("%d min"), minutes)
    }

    private func choiceButton(
        title: String,
        selected: Bool,
        isProOption: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)
                if isProOption {
                    Image(systemName: purchases.isPro ? "sparkles" : "lock.fill")
                        .font(.system(size: 9, weight: .bold))
                }
            }
                .font(.subheadline.weight(selected ? .semibold : .regular))
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(
                    selected
                        ? (isProOption ? DriftTheme.violet : Color.primary)
                        : (isProOption ? DriftTheme.violet.opacity(0.14) : DriftTheme.surface),
                    in: RoundedRectangle(cornerRadius: 15)
                )
                .foregroundStyle(
                    selected
                        ? (isProOption ? Color.white : DriftTheme.background)
                        : (isProOption ? DriftTheme.violet : Color.primary)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 15)
                        .stroke(isProOption ? DriftTheme.violet.opacity(0.42) : DriftTheme.hairline)
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
