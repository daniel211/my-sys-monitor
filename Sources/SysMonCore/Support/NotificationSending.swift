import Foundation

/// Job CI gắn với một thông báo, để khi bấm vào thì mở được trang job / log.
public struct CIJobContext: Equatable {
    public let root: String
    public let start: Date

    public init(root: String, start: Date) {
        self.root = root
        self.start = start
    }
}

/// Nơi gửi thông báo. App dùng `Notifier` (UserNotifications); test dùng bản ghi lại.
public protocol NotificationSending: AnyObject {
    func send(_ title: String, _ body: String, ciJob: CIJobContext?)
}

public extension NotificationSending {
    func send(_ title: String, _ body: String) { send(title, body, ciJob: nil) }
}
