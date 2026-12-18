import AppKit
import SysMonCore
import UserNotifications

/// Gửi thông báo macOS và xử lý khi người dùng bấm vào thông báo CI.
final class Notifier: NSObject, NotificationSending, UNUserNotificationCenterDelegate {
    static let shared = Notifier()

    static let ciCategory = "ci-job"
    private enum Action {
        static let openGitHub = "open-github"
        static let openLog = "open-log"
    }
    private enum InfoKey {
        static let root = "root"
        static let start = "start"
    }

    func setup() {
        let c = UNUserNotificationCenter.current()
        c.delegate = self
        c.setNotificationCategories([
            UNNotificationCategory(identifier: Self.ciCategory, actions: [
                UNNotificationAction(identifier: Action.openGitHub, title: "Mở trên GitHub", options: [.foreground]),
                UNNotificationAction(identifier: Action.openLog, title: "Mở log trên máy", options: [.foreground]),
            ], intentIdentifiers: [])
        ])
        c.requestAuthorization(options: [.alert, .sound]) { ok, err in
            NSLog("SysMon notifications authorized: \(ok) \(err?.localizedDescription ?? "")")
        }
    }

    func send(_ title: String, _ body: String, ciJob: CIJobContext?) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        if let ciJob {
            c.categoryIdentifier = Self.ciCategory
            c.userInfo = [InfoKey.root: ciJob.root, InfoKey.start: ciJob.start.timeIntervalSince1970]
        }
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil)) { err in
            if let err { NSLog("SysMon notify error: \(err.localizedDescription)") }
        }
    }

    // Hiện banner cả khi app đang active
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    // Bấm vào thông báo CI: mặc định mở trang job trên GitHub, không có thì mở log trên máy
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        defer { completionHandler() }
        let content = response.notification.request.content
        guard content.categoryIdentifier == Self.ciCategory,
              let root = content.userInfo[InfoKey.root] as? String,
              let start = content.userInfo[InfoKey.start] as? Double else { return }
        let links = CIJobLinks.resolve(root: root, jobStart: Date(timeIntervalSince1970: start))
        let target: URL?
        switch response.actionIdentifier {
        case Action.openLog: target = links.log ?? links.web
        default:             target = links.web ?? links.log   // open-github hoặc bấm vào thân thông báo
        }
        if let target { DispatchQueue.main.async { NSWorkspace.shared.open(target) } }
    }
}
