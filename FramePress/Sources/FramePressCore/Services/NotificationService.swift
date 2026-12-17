import Foundation
import UserNotifications

public enum NotificationService {
    private static var hasAppBundleIdentity: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"
    }

    public static func requestAuthorizationIfNeeded() {
        guard hasAppBundleIdentity else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    public static func notifyJobCompleted(fileName: String, savedPercentage: Double) {
        guard hasAppBundleIdentity else { return }
        let content = UNMutableNotificationContent()
        content.title = "Video Compression Complete"
        if savedPercentage > 0.5 {
            content.body = "\(fileName) finished — saved \(String(format: "%.0f%%", savedPercentage)) space."
        } else {
            content.body = "\(fileName) finished processing."
        }
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "framepress.job.\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    public static func notifyBatchCompleted(completedCount: Int, failedCount: Int) {
        guard hasAppBundleIdentity else { return }
        let content = UNMutableNotificationContent()
        content.title = "Batch Processing Finished"
        if failedCount == 0 {
            content.body = "All \(completedCount) video(s) completed successfully."
        } else {
            content.body = "\(completedCount) completed, \(failedCount) failed."
        }
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "framepress.batch.\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}
