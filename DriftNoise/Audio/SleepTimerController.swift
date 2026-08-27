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
    private var task: Task<Void, Never>?

    var currentFadeGain: Double {
        guard isActive, activeFadeSeconds > 0 else { return 1 }
        return min(1, max(0, remainingSeconds / activeFadeSeconds))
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
        onFade: @escaping @MainActor (Double) -> Void,
        onFinish: @escaping @MainActor () -> Void
    ) {
        start(
            durationSeconds: TimeInterval(minutes * 60),
            fadeSeconds: TimeInterval(max(1, fadeMinutes) * 60),
            displayFadeMinutes: fadeMinutes,
            persistsAcrossLaunch: true,
            onFade: onFade,
            onFinish: onFinish
        )
    }

    func start(
        until targetDate: Date,
        fadeMinutes: Int,
        onFade: @escaping @MainActor (Double) -> Void,
        onFinish: @escaping @MainActor () -> Void
    ) {
        start(
            durationSeconds: max(1, targetDate.timeIntervalSinceNow),
            fadeSeconds: TimeInterval(max(1, fadeMinutes) * 60),
            displayFadeMinutes: fadeMinutes,
            persistsAcrossLaunch: true,
            onFade: onFade,
            onFinish: onFinish
        )
    }

    func startForTesting(
        seconds: TimeInterval,
        fadeSeconds: TimeInterval,
        onFade: @escaping @MainActor (Double) -> Void,
        onFinish: @escaping @MainActor () -> Void
    ) {
        start(
            durationSeconds: seconds,
            fadeSeconds: fadeSeconds,
            displayFadeMinutes: 0,
            persistsAcrossLaunch: false,
            onFade: onFade,
            onFinish: onFinish
        )
    }

    @discardableResult
    func restoreIfNeeded(
        onFade: @escaping @MainActor (Double) -> Void,
        onFinish: @escaping @MainActor () -> Void
    ) -> Bool {
        didExpireWhileAppWasNotRunning = false
        let defaults = UserDefaults.standard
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
        onFade: @escaping @MainActor (Double) -> Void,
        onFinish: @escaping @MainActor () -> Void
    ) {
        didExpireWhileAppWasNotRunning = false
        cancel(resetVolume: false)
        let duration = max(0.01, durationSeconds)
        let effectiveFadeSeconds = min(max(0.01, fadeSeconds), duration)
        let effectiveDisplayFadeMinutes = min(
            displayFadeMinutes,
            max(1, Int(ceil(duration / 60)))
        )
        let target = Date().addingTimeInterval(duration)
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(duration))
        endDate = target
        remainingSeconds = duration
        self.fadeMinutes = effectiveDisplayFadeMinutes
        activeFadeSeconds = effectiveFadeSeconds
        isActive = true
        if persistsAcrossLaunch {
            let defaults = UserDefaults.standard
            defaults.set(target.timeIntervalSince1970, forKey: Keys.targetWallDate)
            defaults.set(effectiveFadeSeconds, forKey: Keys.fadeSeconds)
            defaults.set(effectiveDisplayFadeMinutes, forKey: Keys.fadeMinutes)
        }

        task = Task { @MainActor [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                let continuousRemaining = clock.now.duration(to: deadline)
                let components = continuousRemaining.components
                let remaining = Double(components.seconds)
                    + Double(components.attoseconds) / 1_000_000_000_000_000_000
                remainingSeconds = max(0, remaining)
                if remaining <= 0 {
                    isActive = false
                    endDate = nil
                    activeFadeSeconds = 0
                    completionCount += 1
                    clearPersistedTimer()
                    onFade(0)
                    onFinish()
                    return
                }

                let fadeDuration = effectiveFadeSeconds
                if remaining < fadeDuration {
                    onFade(max(0, remaining / fadeDuration))
                } else {
                    onFade(1)
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    func cancel(resetVolume: Bool = true, onReset: (@MainActor () -> Void)? = nil) {
        task?.cancel()
        task = nil
        endDate = nil
        remainingSeconds = 0
        isActive = false
        activeFadeSeconds = 0
        clearPersistedTimer()
        if resetVolume { onReset?() }
    }

    private func clearPersistedTimer() {
        let defaults = UserDefaults.standard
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
