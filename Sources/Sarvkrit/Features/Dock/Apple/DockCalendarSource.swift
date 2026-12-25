import EventKit
import Foundation

enum DockAccess {
    case missing
    case denied
    case allowed
}

struct DockCalendarSource {
    let store = EKEventStore()

    func eventsAccess() -> DockAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess, .authorized: return .allowed
        case .notDetermined: return .missing
        default: return .denied
        }
    }

    func remindersAccess() -> DockAccess {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess, .authorized: return .allowed
        case .notDetermined: return .missing
        default: return .denied
        }
    }

    func requestEvents() {
        store.requestFullAccessToEvents { _, _ in }
    }

    func requestReminders() {
        store.requestFullAccessToReminders { _, _ in }
    }

    func today() -> [DockEventLine] {
        let start = Calendar.current.startOfDay(for: Date())
        guard let end = Calendar.current.date(byAdding: .day, value: 1, to: start) else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let events = store.events(matching: predicate).sorted { lhs, rhs in
            if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay }
            return lhs.startDate < rhs.startDate
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return events.prefix(3).map { event in
            DockEventLine(
                id: event.eventIdentifier ?? UUID().uuidString,
                time: event.isAllDay ? "All day" : formatter.string(from: event.startDate),
                title: event.title ?? "Event",
                allDay: event.isAllDay
            )
        }
    }

    func dueToday(_ done: @escaping ([DockReminderLine]) -> Void) {
        let end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: end, calendars: nil)
        store.fetchReminders(matching: predicate) { reminders in
            let now = Date()
            let lines = (reminders ?? []).prefix(4).map { reminder in
                DockReminderLine(
                    id: reminder.calendarItemIdentifier,
                    title: reminder.title ?? "Reminder",
                    overdue: reminder.dueDateComponents?.date.map { $0 < now } ?? false
                )
            }
            DispatchQueue.main.async { done(lines) }
        }
    }

    func complete(reminderID: String) {
        let predicate = store.predicateForReminders(in: nil)
        store.fetchReminders(matching: predicate) { reminders in
            if let reminder = reminders?.first(where: { $0.calendarItemIdentifier == reminderID }) {
                reminder.isCompleted = true
                try? self.store.save(reminder, commit: true)
            }
        }
    }

    func add(title: String) {
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        reminder.calendar = store.defaultCalendarForNewReminders()
        try? store.save(reminder, commit: true)
    }
}
