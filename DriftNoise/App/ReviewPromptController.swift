import Foundation

/// Keeps only local listening-day and request history. StoreKit decides whether
/// a request actually displays; an attempt is never treated as a submitted rating.
@MainActor
final class ReviewPromptController {
    private struct History: Codable {
        var listeningDays: [Date] = []
        var lastRequestDate: Date?
        var lastRequestVersion: String?
    }

    private struct ListeningSession {
        let startedAt: Date
        let uptime: TimeInterval
    }

    private static let historyKey = "drift.reviewPrompt.history"
    private let defaults: UserDefaults
    private let calendar: Calendar
    private let now: () -> Date
    private let uptime: () -> TimeInterval
    private var history: History
    private var session: ListeningSession?

    init(
        defaults: UserDefaults = .standard,
        calendar: Calendar = .autoupdatingCurrent,
        now: @escaping () -> Date = Date.init,
        uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.defaults = defaults
        self.calendar = calendar
        self.now = now
        self.uptime = uptime
        history = defaults.data(forKey: Self.historyKey).flatMap {
            try? JSONDecoder().decode(History.self, from: $0)
        } ?? History()
    }

    /// Audio state changes reach this even while SwiftUI is in the background.
    /// Preview playback is excluded by AppModel. Pauses end the current session.
    func playbackChanged(isPlaying: Bool) {
        recordQualifiedSession()
        if isPlaying {
            if session == nil {
                session = ListeningSession(startedAt: now(), uptime: uptime())
            }
        } else {
            session = nil
        }
    }

    /// Called only on foreground entry, after the interface has settled.
    /// Never requests on the day the third listening session is completed.
    func prepareRequest(version: String, canPresent: Bool) -> Bool {
        recordQualifiedSession()
        let date = now()
        let hour = calendar.component(.hour, from: date)
        guard canPresent, session == nil,
              !version.isEmpty,
              history.listeningDays.count >= 3,
              let lastListeningDay = history.listeningDays.max(),
              calendar.startOfDay(for: lastListeningDay) < calendar.startOfDay(for: date),
              (9..<20).contains(hour),
              history.lastRequestVersion != version else { return false }
        if let lastRequestDate = history.lastRequestDate,
           date.timeIntervalSince(lastRequestDate) < 180 * 24 * 60 * 60 {
            return false
        }

        // Persist before invoking StoreKit, including when the system suppresses
        // its prompt. Require three fresh listening days before a future attempt.
        history.lastRequestDate = date
        history.lastRequestVersion = version
        history.listeningDays = []
        save()
        return true
    }

    private func recordQualifiedSession() {
        guard let session, uptime() - session.uptime >= 10 * 60 else { return }
        let day = calendar.startOfDay(for: session.startedAt)
        guard !history.listeningDays.contains(where: { calendar.isDate($0, inSameDayAs: day) })
        else { return }
        history.listeningDays.append(day)
        history.listeningDays = Array(history.listeningDays.sorted().suffix(3))
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(history) else { return }
        defaults.set(data, forKey: Self.historyKey)
    }
}
