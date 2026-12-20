import Foundation
import SnaplineCore
import UserNotifications

/// Bundle-safe local reminder scheduler using `UNUserNotificationCenter`.
enum NotificationService {
    private static let prefix = "snapline.reminder."

    static var isSupported: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    static func sync(items: [SnapItem]) {
        guard isSupported else { return }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
                return
            }
            center.getPendingNotificationRequests { pending in
                let stale = pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
                center.removePendingNotificationRequests(withIdentifiers: stale)
                for item in items where !item.isArchived {
                    guard let fireAt = item.reminder?.fireAt, fireAt > Date() else { continue }
                    enqueue(item, fireAt: fireAt, in: center)
                }
            }
        }
    }

    static func schedule(_ item: SnapItem, onDenied: (() -> Void)? = nil) {
        guard isSupported else { return }
        guard !item.isArchived, let fireAt = item.reminder?.fireAt, fireAt > Date() else {
            cancel(item.id)
            return
        }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized, .provisional:
                enqueue(item, fireAt: fireAt, in: center)
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    if granted {
                        enqueue(item, fireAt: fireAt, in: center)
                    } else {
                        DispatchQueue.main.async { onDenied?() }
                    }
                }
            case .denied:
                DispatchQueue.main.async { onDenied?() }
            default:
                break
            }
        }
    }

    static func cancel(_ id: UUID) {
        guard isSupported else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [prefix + id.uuidString])
    }

    static func itemID(from identifier: String) -> UUID? {
        guard identifier.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(identifier.dropFirst(prefix.count)))
    }

    private static func enqueue(_ item: SnapItem, fireAt: Date, in center: UNUserNotificationCenter) {
        let content = UNMutableNotificationContent()
        content.title = item.meetingPlatform != nil ? "Meeting starting" : "Snapline Reminder"
        content.body = item.title
        content.sound = .default
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireAt)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(identifier: prefix + item.id.uuidString, content: content, trigger: trigger)
        center.add(request)
    }
}
