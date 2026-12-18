import Foundation

/// Cảnh báo disk sắp đầy / CPU / RAM quá tải / máy nóng, có chống spam (hysteresis + cooldown).
public final class ResourceAlerts {
    // Ngưỡng
    public static let diskWarnPct = 10.0
    public static let diskWarnBytes: Int64 = 15_000_000_000
    public static let cpuWarnPct = 90.0
    public static let cpuClearPct = 70.0
    public static let cpuWindow = 30                       // 30 mẫu x 2s = 60s liên tục
    public static let memWarnDuration: TimeInterval = 60   // pressure warning kéo dài bao lâu thì báo

    // Cooldown: nếu vẫn quá ngưỡng thì báo lại sau
    public static let diskCooldown: TimeInterval = 3600
    public static let cpuCooldown: TimeInterval = 1800
    public static let memCooldown: TimeInterval = 1800
    public static let heatCooldown: TimeInterval = 1800

    private let notifier: NotificationSending
    private let enabled: () -> Bool
    private var cpuSamples: [Double] = []
    private var diskAlerted = false, lastDisk = Date.distantPast
    private var cpuAlerted = false, lastCPU = Date.distantPast
    private var memAlerted = false, lastMem = Date.distantPast
    private var memWarnSince: Date?
    private var heatAlerted = false, lastHeat = Date.distantPast

    public init(notifier: NotificationSending, enabled: @escaping () -> Bool = { Prefs.notifyResource }) {
        self.notifier = notifier
        self.enabled = enabled
    }

    public func evaluate(_ s: Snapshot, now: Date = Date()) {
        cpuSamples.append(s.cpu)
        if cpuSamples.count > Self.cpuWindow { cpuSamples.removeFirst(cpuSamples.count - Self.cpuWindow) }
        guard enabled() else { return }
        checkDisk(s, now: now)
        checkMemory(s, now: now)
        checkThermal(s, now: now)
        checkCPU(s, now: now)
    }

    private func checkDisk(_ s: Snapshot, now: Date) {
        guard s.diskTotal > 0 else { return }
        let low = s.diskFreePct < Self.diskWarnPct || s.diskFree < Self.diskWarnBytes
        if low && (!diskAlerted || now.timeIntervalSince(lastDisk) > Self.diskCooldown) {
            notifier.send("💾 Ổ đĩa sắp đầy",
                "Chỉ còn \(Fmt.bytes(s.diskFree)) (\(Fmt.pct(s.diskFreePct))) trống trên /. Build CI có thể lỗi — dọn DerivedData, simulator, cache.")
            diskAlerted = true; lastDisk = now
        } else if !low && s.diskFreePct > Self.diskWarnPct + 2 && s.diskFree > Self.diskWarnBytes + 5_000_000_000 {
            diskAlerted = false
        }
    }

    /// Memory pressure (giống màu vàng/đỏ của Activity Monitor):
    /// critical -> báo ngay; warning kéo dài >= 60s -> báo.
    private func checkMemory(_ s: Snapshot, now: Date) {
        if s.memPressure >= 2 {
            if memWarnSince == nil { memWarnSince = now }
        } else {
            memWarnSince = nil
        }
        let critical = s.memPressure >= 4
        let warnLong = memWarnSince.map { now.timeIntervalSince($0) >= Self.memWarnDuration } ?? false
        if (critical || warnLong) && (!memAlerted || now.timeIntervalSince(lastMem) > Self.memCooldown) {
            let top = s.topMem.prefix(3).map { "\($0.name) \(Fmt.bytes($0.rssBytes))" }.joined(separator: ", ")
            let swap = s.swapUsed > 0 ? " • swap \(Fmt.bytes(Int64(s.swapUsed)))" : ""
            notifier.send(critical ? "🧠 RAM quá tải (critical)" : "🧠 RAM đang căng (warning)",
                "Đã dùng \(Fmt.bytes(Int64(s.memUsed))) / \(Fmt.bytes(Int64(s.memTotal)))\(swap)\(Self.ciSuffix(s)). Top: \(top)")
            memAlerted = true; lastMem = now
        } else if s.memPressure < 2 {
            memAlerted = false
        }
    }

    /// macOS chỉ công khai trạng thái nhiệt (không có °C qua API public).
    /// serious = máy đã bắt đầu giảm hiệu năng (throttle), critical = rất nóng.
    private func checkThermal(_ s: Snapshot, now: Date) {
        let hot = s.thermal == .serious || s.thermal == .critical
        if hot && (!heatAlerted || now.timeIntervalSince(lastHeat) > Self.heatCooldown) {
            let critical = s.thermal == .critical
            notifier.send(critical ? "🌡️ Máy rất nóng (critical)" : "🌡️ Máy đang nóng — giảm hiệu năng",
                "CPU \(Fmt.pct(s.cpu))\(Self.ciSuffix(s)). Build sẽ chậm hơn. Top: \(Self.topCPU(s))")
            heatAlerted = true; lastHeat = now
        } else if s.thermal == .nominal {
            heatAlerted = false
        }
    }

    /// CPU trung bình trong cửa sổ `cpuWindow` mẫu.
    private func checkCPU(_ s: Snapshot, now: Date) {
        guard cpuSamples.count == Self.cpuWindow else { return }
        let avg = cpuSamples.reduce(0, +) / Double(cpuSamples.count)
        if avg >= Self.cpuWarnPct && (!cpuAlerted || now.timeIntervalSince(lastCPU) > Self.cpuCooldown) {
            notifier.send("🔥 CPU quá tải",
                "CPU trung bình \(Fmt.pct(avg)) trong 1 phút\(Self.ciSuffix(s)). Top: \(Self.topCPU(s))")
            cpuAlerted = true; lastCPU = now
        } else if avg < Self.cpuClearPct {
            cpuAlerted = false
        }
    }

    private static func topCPU(_ s: Snapshot) -> String {
        s.topCPU.prefix(3).map { "\($0.name) \(Int($0.cpu))%" }.joined(separator: ", ")
    }

    private static func ciSuffix(_ s: Snapshot) -> String {
        s.ciBusy > 0 ? " • CI đang chạy \(s.ciBusy) job" : ""
    }
}
