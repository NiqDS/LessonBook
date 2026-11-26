import SwiftUI
import UserNotifications

@MainActor
final class Store: ObservableObject {
    @Published private(set) var book = Book()
    @Published var problem: String?
    private var readFailed = false
    private let file: URL
    private var revision = 0
    private var scheduling = false
    private var requestedPermission = false

    init() {
        let directory = URL.applicationSupportDirectory.appending(path: "LessonBook", directoryHint: .isDirectory)
        file = directory.appending(path: "book.json")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: file.path) {
                book = try JSONDecoder().decode(Book.self, from: Data(contentsOf: file))
            }
        } catch {
            readFailed = true
            problem = "Your lesson book could not be opened. Reopen the app to try again. \(error.localizedDescription)"
        }
    }

    @discardableResult func save(_ update: (inout Book) -> Void) -> Bool {
        guard !readFailed else {
            problem = "Reopen your lesson book before making changes."
            return false
        }
        var next = book
        update(&next)
        do {
            try JSONEncoder().encode(next).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            book = next
            refreshNotifications()
            return true
        } catch {
            problem = "The change could not be saved. \(error.localizedDescription)"
            return false
        }
    }

    func refreshNotifications() {
        revision += 1
        guard !scheduling, !readFailed else { return }
        scheduling = true
        Task {
            while true {
                let pass = revision
                do { try await schedule(book) }
                catch { problem = "Evening reminders could not be scheduled. \(error.localizedDescription)" }
                if pass == revision { break }
            }
            scheduling = false
        }
    }

    private func schedule(_ snapshot: Book) async throws {
        let center = UNUserNotificationCenter.current()
        let existing = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("lesson-evening-") }
        guard snapshot.notificationsEnabled, let earliest = snapshot.lessons.filter({ !$0.paid }).map(\.end).min() else {
            center.removePendingNotificationRequests(withIdentifiers: existing)
            center.removeAllDeliveredNotifications()
            return
        }
        var status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined && !requestedPermission {
            requestedPermission = true
            _ = try await center.requestAuthorization(options: [.alert, .sound])
            status = await center.notificationSettings().authorizationStatus
        }
        guard [.authorized, .provisional, .ephemeral].contains(status) else { return }
        let cal = Calendar.autoupdatingCurrent
        let time = DateComponents(hour: snapshot.eveningHour, minute: snapshot.eveningMinute)
        let now = Date()
        guard let upcoming = cal.nextDate(after: now, matching: time, matchingPolicy: .nextTime) else { return }
        let content = UNMutableNotificationContent()
        content.title = "Evening payment review"
        content.body = "Open your unpaid lessons to review balances and prepare family reminders."
        content.sound = .default
        var wanted = Set<String>()
        if earliest <= upcoming {
            let id = "lesson-evening-daily"
            try await center.add(.init(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: time, repeats: true)))
            wanted.insert(id)
        } else if let first = cal.nextDate(after: earliest.addingTimeInterval(-1), matching: time, matchingPolicy: .nextTime) {
            // iOS has a finite pending-request quota. Opening the planner refreshes the schedule.
            for offset in 0..<60 {
                guard let night = cal.date(byAdding: .day, value: offset, to: first) else { continue }
                let id = "lesson-evening-\(offset)"
                let components = cal.dateComponents([.year, .month, .day, .hour, .minute], from: night)
                try await center.add(.init(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)))
                wanted.insert(id)
            }
        }
        center.removePendingNotificationRequests(withIdentifiers: existing.filter { !wanted.contains($0) })
    }
}

final class NotificationDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, ObservableObject {
    @Published var reviewRequested = false
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run { reviewRequested = true }
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
