import Foundation
import WoandersCore

/// Everything the app does on its own: reset on time, go on after an interruption, notify.
extension MapViewModel {
    static let resetDelays: [TimeInterval] = [1_800, 3_600, 7_200, 14_400]
    /// Short dropouts stay silent.
    private static let lossNoticeDelay: TimeInterval = 20
    private static let resumeLimit: TimeInterval = 600
    private static let retryDelay: TimeInterval = 60

    /// Runs every two seconds, after the connection was checked.
    func runAutomation(now: Date = .now) async {
        reportLoss(now: now)
        resumeInterruptedTrip(now: now)
        await resetIfDue(now: now)
        updateSleepPrevention(now: now)
    }

    // MARK: Reset on time

    /// A time makes sense only while the iPhone is, or may be, somewhere else.
    var canScheduleReset: Bool { places.active != nil }

    func scheduleReset(at date: Date?) {
        guard date == nil || canScheduleReset else { return }
        resetDate = date
        nextResetAttempt = date
        hasReportedDelay = false
        if date != nil { notifications.prepare() }
        updateSleepPrevention(now: .now)
    }

    func scheduleReset(in delay: TimeInterval) { scheduleReset(at: .now.addingTimeInterval(delay)) }

    /// The next time the clock shows the hour and minute of `time`, today or tomorrow.
    static func nextDate(matching time: Date, after now: Date = .now, calendar: Calendar = .current) -> Date? {
        calendar.nextDate(after: now, matching: calendar.dateComponents([.hour, .minute], from: time),
                          matchingPolicy: .nextTime)
    }

    private func resetIfDue(now: Date) async {
        guard let resetDate else { return }
        guard let active = places.active else { return scheduleReset(at: nil) }
        guard now >= resetDate, now >= nextResetAttempt ?? resetDate, !isWorking else { return }
        if deviceStatus.readyDevice?.id == active.deviceID {
            await resetLocation()
            if places.active == nil {
                notifications.post(title: "Zurückgesetzt", body: "Dein iPhone nutzt wieder den echten Standort.")
                return
            }
            nextResetAttempt = now.addingTimeInterval(Self.retryDelay)
        }
        guard !hasReportedDelay else { return }
        hasReportedDelay = true
        notifications.post(title: "Zurücksetzen noch nicht möglich",
                           body: "Entsperre dein iPhone und prüf die Verbindung. Woanders holt es dann nach.")
    }

    /// An idle Mac would sleep through the reset.
    private func updateSleepPrevention(now: Date) {
        let isNeeded = resetDate.map { now < $0.addingTimeInterval(300) } ?? false
        if isNeeded, sleepPrevention == nil {
            sleepPrevention = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleSystemSleepDisabled], reason: "Scheduled reset")
        } else if !isNeeded, let activity = sleepPrevention {
            ProcessInfo.processInfo.endActivity(activity)
            sleepPrevention = nil
        }
    }

    // MARK: Interruptions

    private func reportLoss(now: Date) {
        guard let lostSince, now.timeIntervalSince(lostSince) >= Self.lossNoticeDelay else { return }
        self.lostSince = nil
        guard let active = places.active else { return }
        if let trip, trip.interruption != nil {
            notifications.post(title: "Fahrt angehalten",
                               body: "Die Verbindung zum iPhone ist abgerissen. Kommt sie bald zurück, geht es nach \(trip.destination.name) weiter.")
        } else {
            notifications.post(title: "Verbindung zum iPhone getrennt",
                               body: "Zuletzt gesetzt: \(active.place.name). Ob es noch dort steht, ist nicht sicher.")
        }
    }

    private func resumeInterruptedTrip(now: Date) {
        guard let trip, trip.phase == .paused, let interruption = trip.interruption else { return }
        if now.timeIntervalSince(interruption.since) > Self.resumeLimit {
            // Too long: people decide themselves whether the trip still makes sense.
            trip.interruption = nil
        } else if now >= interruption.retryDate, deviceStatus.readyDevice?.id == places.active?.deviceID {
            resumeTrip(isAutomatic: true)
        }
    }

    // MARK: Menu bar

    var canSetFromMenu: Bool { deviceStatus.readyDevice != nil && !isWorking && !isTripUnderway }

    func setFromMenu(_ place: Place) async {
        guard canSetFromMenu else { return }
        cancelPlanning()
        select(place)
        await setLocation()
        reportErrorFromMenu()
    }

    func resetFromMenu() async {
        await resetLocation()
        reportErrorFromMenu()
    }

    /// The window with the error may be closed.
    private func reportErrorFromMenu() {
        if let error { notifications.post(title: error.title, body: error.advice) }
    }
}

extension Date {
    /// "18:00", or "Morgen, 08:00" if it is not today.
    var timeLabel: String {
        Calendar.current.isDateInToday(self)
            ? formatted(.dateTime.hour().minute().locale(Locale(identifier: "de_AT"))) : relativeLabel
    }
}
