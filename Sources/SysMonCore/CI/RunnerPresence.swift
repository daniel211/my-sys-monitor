import Foundation

/// Nhớ các runner đã từng thấy (lưu qua các lần mở app) và báo khi runner dừng / chạy lại.
public final class RunnerPresence {
    public static let grace: TimeInterval = 30       // runner tự cập nhật / restart thường xong trong < 30s
    public static let bootGrace: TimeInterval = 90   // sau khi SysMon mở (VD sau khởi động máy), chờ runner lên

    private let defaults: UserDefaults
    private let storeKey = "knownRunners"
    private let started: Date
    private let notifier: NotificationSending
    private let enabled: () -> Bool
    private var known: [String: [String: String]]   // id -> {kind, label}
    private var lastSeen: [String: Date] = [:]
    private var wasBusy: [String: Bool] = [:]
    private var alerted: Set<String> = []

    public init(notifier: NotificationSending,
                enabled: @escaping () -> Bool = { Prefs.notifyCI },
                defaults: UserDefaults = .standard,
                now: Date = Date()) {
        self.notifier = notifier
        self.enabled = enabled
        self.defaults = defaults
        started = now
        known = defaults.dictionary(forKey: storeKey) as? [String: [String: String]] ?? [:]
    }

    public static func id(_ r: RunnerInfo) -> String { r.kind.rawValue + "|" + r.root }

    /// Bỏ theo dõi runner đã gỡ có chủ đích.
    public func forget(_ id: String) {
        known[id] = nil; lastSeen[id] = nil; wasBusy[id] = nil; alerted.remove(id)
        defaults.set(known, forKey: storeKey)
    }

    private func notify(_ title: String, _ body: String) {
        if enabled() { notifier.send(title, body) }
    }

    public func evaluate(_ runners: [RunnerInfo], now: Date = Date()) -> [StoppedRunner] {
        var present = Set<String>()
        var changed = false
        for r in runners {
            let id = Self.id(r)
            present.insert(id)
            if known[id]?["label"] != r.displayName {
                known[id] = ["kind": r.kind.rawValue, "label": r.displayName]; changed = true
            }
            if alerted.remove(id) != nil {
                let down = lastSeen[id].map { " sau " + Fmt.duration(now.timeIntervalSince($0)) } ?? ""
                notify("✅ Runner CI chạy lại: \(r.displayName)", "\(r.kind) • hoạt động trở lại\(down)")
            }
            lastSeen[id] = now
            wasBusy[id] = r.busy
        }
        if changed { defaults.set(known, forKey: storeKey) }

        var stopped: [StoppedRunner] = []
        for (id, info) in known where !present.contains(id) {
            let seen = lastSeen[id]
            let since = seen ?? started
            guard now.timeIntervalSince(since) >= (seen == nil ? Self.bootGrace : Self.grace) else { continue }
            let kind = info["kind"] ?? "", label = info["label"] ?? id
            stopped.append(StoppedRunner(id: id, kind: kind, label: label, since: since, neverSeen: seen == nil))
            if alerted.insert(id).inserted {
                let body = seen == nil
                    ? "\(kind) • không chạy từ lúc SysMon khởi động. Máy sẽ không nhận job CI."
                    : "\(kind)\(wasBusy[id] == true ? " • dừng khi đang chạy job" : "") • Máy sẽ không nhận job CI cho tới khi runner chạy lại."
                notify("⛔ Runner CI đã dừng: \(label)", body)
            }
        }
        return stopped.sorted { $0.label < $1.label }
    }
}
