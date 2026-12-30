import AppKit
import SwiftUI
import SysMonCore

/// Cửa sổ nổi luôn nằm trên các app khác, có mặt ở mọi Space, không giành focus.
/// Hiện hay ẩn chỉ phụ thuộc `PrefKey.showFloatingPanel`; mọi hàm chạy trên main thread.
final class FloatingPanelController: NSObject, NSWindowDelegate {
    private let mon: Monitor
    private var panel: NSPanel?
    private var observers: [NSObjectProtocol] = []
    /// Góc trên trái, giữ cố định khi nội dung đổi chiều cao (VD: thêm runner).
    private var topLeft = CGPoint.zero
    private var isAdjusting = false

    init(mon: Monitor) {
        self.mon = mon
        super.init()
        // Phải đợi app khởi động xong: AppKit cũng ghi UserDefaults trong lúc tạo NSApplication,
        // tạo cửa sổ ở thời điểm đó sẽ crash.
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didFinishLaunchingNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.start() })
    }

    private func start() {
        // Thông báo được gửi đồng bộ, kể cả khi đang dở `show()`; hoãn lại để `sync()` không chạy lồng nhau.
        observers.append(NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in DispatchQueue.main.async { self?.sync() } })
        sync()
    }

    private func sync() {
        let wanted = Prefs.showFloatingPanel
        guard wanted != (panel != nil) else { return }
        if wanted { show() } else { hide() }
    }

    private func show() {
        let host = NSHostingController(rootView: FloatingPanelView(mon: mon))
        host.sizingOptions = .preferredContentSize
        let p = NSPanel(contentRect: .zero,
                        styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.title = "SysMon"
        p.isReleasedWhenClosed = false
        p.level = .floating
        p.hidesOnDeactivate = false
        p.becomesKeyOnlyIfNeeded = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentViewController = host
        p.setContentSize(host.view.fittingSize)

        let size = p.frame.size
        if p.setFrameUsingName(PrefKey.floatingPanelFrame) {
            topLeft = CGPoint(x: p.frame.minX, y: p.frame.maxY)
            p.setContentSize(host.view.fittingSize)
        } else if let visible = NSScreen.main?.visibleFrame {
            let o = FloatingPlacement.defaultOrigin(size: size, visible: visible)
            topLeft = CGPoint(x: o.x, y: o.y + size.height)
        }
        panel = p
        keepOnScreen()
        p.setFrameAutosaveName(PrefKey.floatingPanelFrame)
        p.delegate = self
        p.orderFrontRegardless()
    }

    private func hide() {
        panel?.delegate = nil
        panel?.close()
        panel = nil
    }

    private func keepOnScreen() {
        guard let p = panel, let visible = (p.screen ?? NSScreen.main)?.visibleFrame else { return }
        let o = FloatingPlacement.origin(topLeft: topLeft, size: p.frame.size, visible: visible)
        guard o != p.frame.origin else { return }
        isAdjusting = true
        p.setFrameOrigin(o)
        isAdjusting = false
    }

    // MARK: NSWindowDelegate

    /// Nút đóng trên cửa sổ = tắt tuỳ chọn, để lần mở app sau không hiện lại.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        UserDefaults.standard.set(false, forKey: PrefKey.showFloatingPanel)
        return false
    }

    func windowDidMove(_ notification: Notification) {
        guard !isAdjusting, let p = panel else { return }
        topLeft = CGPoint(x: p.frame.minX, y: p.frame.maxY)
    }

    func windowDidResize(_ notification: Notification) { keepOnScreen() }
}
