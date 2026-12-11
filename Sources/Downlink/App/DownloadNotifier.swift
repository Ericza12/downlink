import Foundation
import UserNotifications

final class DownloadNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = DownloadNotifier()

    private let center = UNUserNotificationCenter.current()

    private override init() {
        super.init()
    }

    func configure() {
        center.delegate = self
    }

    func requestAuthorization() {
        configure()
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func notifyCompleted(title: String) {
        send(title: "下载完成", body: title)
    }

    func notifyFailed(title: String, error: String) {
        let detail = error.isEmpty ? title : "\(title)\n\(error)"
        send(title: "下载失败", body: String(detail.prefix(240)))
    }

    private func send(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        center.add(request)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}
