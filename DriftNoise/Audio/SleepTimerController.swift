import Foundation
import Observation

@MainActor
@Observable
final class SleepTimerController {
    private(set) var endDate: Date?
    private(set) var remainingSeconds: TimeInterval = 0
    private(set) var isActive = false
    private(set) var fadeMinutes = 5
    private(set) var completionCount = 0
    private(set) var didExpireWhileAppWasNotRunning = false
    private var activeFadeSeconds: TimeInterval = 0
    @ObservationIgnored private var deadline: ContinuousClock.Instant?
    private var task: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// On wake, an interruption-ended notification can precede the next tick.
    /// Never authorize playback from a stale remainingSeconds snapshot.
    var hasReachedDeadline: Bool {
        guard let deadline else { return false }
        return ContinuousClock.now >= deadline
    }

    var currentFadeGain: Double {
        guard isActive, let deadline, activeFadeSeconds > 0 else { return 1 }
        return min(1, Self.remaining(until: deadline, at: .now) / activeFadeSeconds)
    }

    private static func remaining(
        until deadline: ContinuousClock.Instant,
        at now: ContinuousClock.Instant
    ) -> TimeInterval {
        let components = now.duration(to: deadline).components
        return max(0, Double(components.seconds) + Double(components.attoseconds) / 1e18)
    }

    var remainingText: String {
        guard isActive else { return AppLocalization.string("Off") }
        let totalMinutes = max(1, Int(ceil(remainingSeconds / 60)))
        if totalMinutes >= 60 {
            return String(
                format: AppLocalization.string("%dh %dm"),
                totalMinutes / 60,
                totalMinutes % 60
            )
        }
        return String(format: AppLocalization.string("%d min"), totalMinutes)
    }

    func start(
        minutes: Int,
        fadeMinutes: Int,
        onTick: @escaping @MainActor () -> Void = {},
        onFade: @escaping @MainActor (Double) -> Void,
        onFinish: @escaping @MainActor () -> Void
    ) {
        start(
            durationSeconds: TimeInterval(minutes * 60),
            fadeSeconds: TimeInterval(max(1, fadeMinutes) * 60),
            displayFadeMinutes: fadeMinutes,
            persistsAcrossLaunch: true,
            onTick: onTick,
            onFade: onFade,
            onFinish: onFinish
        )
    }

    func start(
        until targetDate: Date,
        fadeMinutes: Int,
        onTick: @escaping @MainActor () -> Void = {},
        onFade: @escaping @MainActor (Double) -> Void,
        onFinish: @escaping @MainActor () -> Void
    ) {
        start(
            durationSeconds: max(1, targetDate.timeIntervalSinceNow),
            fadeSeconds: TimeInterval(max(1, fadeMinutes) * 60),
            displayFadeMinutes: fadeMinutes,
            persistsAcrossLaunch: true,
            onTick: onTick,
            onFade: onFade,
            onFinish: onFinish
        )
    }

    func startForTesting(
        seconds: TimeInterval,
        fadeSeconds: TimeInterval,
        onTick: @escaping @MainActor () -> Void = {},
        onFade: @escaping @MainActor (Double) -> Void,
        onFinish: @escaping @MainActor () -> Void
    ) {
        start(
            durationSeconds: seconds,
            fadeSeconds: fadeSeconds,
            displayFadeMinutes: 0,
            persistsAcrossLaunch: false,
            onTick: onTick,
            onFade: onFade,
            onFinish: onFinish
        )
    }

    @discardableResult
    func restoreIfNeeded(
        onTick: @escaping @MainActor () -> Void = {},
        onFade: @escaping @MainActor (Double) -> Void,
        onFinish: @escaping @MainActor () -> Void
    ) -> Bool {
        didExpireWhileAppWasNotRunning = false
        let target = defaults.double(forKey: Keys.targetWallDate)
        let fadeSeconds = defaults.double(forKey: Keys.fadeSeconds)
        let displayFadeMinutes = defaults.integer(forKey: Keys.fadeMinutes)
        guard target > 0 else { return false }
        let remaining = Date(timeIntervalSince1970: target).timeIntervalSinceNow
        guard remaining > 0 else {
            // The process may have been reclaimed while a sleep timer was
            // active. Preserve the user's stop intent on the next launch;
            // otherwise the auto-play preference could unexpectedly start
            // audio again after the timer already elapsed.
            didExpireWhileAppWasNotRunning = true
            completionCount += 1
            clearPersistedTimer()
            return false
        }
        start(
            durationSeconds: remaining,
            fadeSeconds: max(1, fadeSeconds),
            displayFadeMinutes: displayFadeMinutes,
            persistsAcrossLaunch: true,
            preserveFadeDuration: true,
            onTick: onTick,
            onFade: onFade,
            onFinish: onFinish
        )
        return true
    }

    private func start(
        durationSeconds: TimeInterval,
        fadeSeconds: TimeInterval,
        displayFadeMinutes: Int,
        persistsAcrossLaunch: Bool,
        preserveFadeDuration: Bool = false,
        onTick: @escaping @MainActor () -> Void,
        onFade: @escaping @MainActor (Double) -> Void,
        onFinish: @escaping @MainActor () -> Void
    ) {
        didExpireWhileAppWasNotRunning = false
        cancel(resetVolume: false)
        let duration = max(0.01, durationSeconds)
        // Restoration resumes the original fade envelope. Clamping it to the
        // remaining time would restart an already fading scene at full volume.
        let effectiveFadeSeconds = preserveFadeDuration
            ? max(0.01, fadeSeconds)
            : min(max(0.01, fadeSeconds), duration)
        let effectiveDisplayFadeMinutes = preserveFadeDuration ? displayFadeMinutes : min(
            displayFadeMinutes,
            max(1, Int(ceil(duration / 60)))
        )
        let target = Date().addingTimeInterval(duration)
        let clock = ContinuousClock()
        let start = clock.now
        let deadline = start.advanced(by: .seconds(duration))
        self.deadline = deadline
        endDate = target
        remainingSeconds = duration
        self.fadeMinutes = effectiveDisplayFadeMinutes
        activeFadeSeconds = effectiveFadeSeconds
        isActive = true
        if persistsAcrossLaunch {
            defaults.set(target.timeIntervalSince1970, forKey: Keys.targetWallDate)
            defaults.set(effectiveFadeSeconds, forKey: Keys.fadeSeconds)
            defaults.set(effectiveDisplayFadeMinutes, forKey: Keys.fadeMinutes)
        }

        // Set the restored gain before the caller can start playback.
        let initialGain = currentFadeGain
        onFade(initialGain)
        onTick()
        task = Task { @MainActor [weak self] in
            var lastGain = initialGain
            var lastTick = start
            var remaining = duration
            while !Task.isCancelled {
                let delay = Self.tickInterval(
                    remainingSeconds: remaining,
                    fadeSeconds: effectiveFadeSeconds
                )
                do {
                    try await clock.sleep(until: min(deadline, lastTick.advanced(by: .seconds(delay))))
                } catch {
                    return
                }
                guard !Task.isCancelled, let self else { return }
                lastTick = clock.now
                remaining = Self.remaining(until: deadline, at: lastTick)
                remainingSeconds = remaining
                if remaining <= 0 {
                    isActive = false
                    endDate = nil
                    self.deadline = nil
                    activeFadeSeconds = 0
                    completionCount += 1
                    clearPersistedTimer()
                    onFade(0)
                    onTick()
                    onFinish()
                    return
                }

                let gain = min(1, max(0, remaining / effectiveFadeSeconds))
                if gain != lastGain {
                    onFade(gain)
                    lastGain = gain
                }
                onTick()
            }
        }
    }

    static func tickInterval(
        remainingSeconds: TimeInterval,
        fadeSeconds: TimeInterval
    ) -> TimeInterval {
        if remainingSeconds <= fadeSeconds {
            return max(0.01, min(0.25, remainingSeconds))
        }
        let minuteBoundary = remainingSeconds.truncatingRemainder(dividingBy: 60)
        return max(0.01, min(
            30,
            remainingSeconds - fadeSeconds,
            minuteBoundary > 0.01 ? minuteBoundary : 60
        ))
    }

    func cancel(resetVolume: Bool = true, onReset: (@MainActor () -> Void)? = nil) {
        task?.cancel()
        task = nil
        endDate = nil
        deadline = nil
        remainingSeconds = 0
        isActive = false
        activeFadeSeconds = 0
        clearPersistedTimer()
        if resetVolume { onReset?() }
    }

    private func clearPersistedTimer() {
        defaults.removeObject(forKey: Keys.targetWallDate)
        defaults.removeObject(forKey: Keys.fadeSeconds)
        defaults.removeObject(forKey: Keys.fadeMinutes)
    }

    private enum Keys {
        static let targetWallDate = "drift.timer.targetWallDate"
        static let fadeSeconds = "drift.timer.fadeSeconds"
        static let fadeMinutes = "drift.timer.fadeMinutes"
    }
}
