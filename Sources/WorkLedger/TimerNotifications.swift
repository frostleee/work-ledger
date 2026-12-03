import Foundation
import UserNotifications

/// Local macOS notifications. This never requires APNs, a server, or network access.
final class TimerNotifications: NSObject, UNUserNotificationCenterDelegate {
    private let center: UNUserNotificationCenter
    private var checkedPermission = false

    override init() {
        center = UNUserNotificationCenter.current()
        super.init()
        center.delegate = self
    }

    func requestPermissionIfNeeded() {
        guard !checkedPermission else { return }
        checkedPermission = true
        center.getNotificationSettings { [center] settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
    }

    func post(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)) { error in
            if let error {
                NSLog("WorkLedger could not post a timer notification: %@", error.localizedDescription)
            }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
}
