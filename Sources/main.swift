// SysMon — menu bar monitor cho macOS: CPU, RAM, Disk, Network, CI runner.
// Build: ./build.sh  (không cần Xcode project, chỉ cần swiftc)
import SwiftUI
import Charts
import Darwin
import ServiceManagement
import UserNotifications

// MARK: - Models

struct ProcInfo: Identifiable {
    let pid: Int32
    let ppid: Int32
    let cpu: Double
    let rssKB: Int
    let path: String
    var id: Int32 { pid }
    var name: String { (path as NSString).lastPathComponent }
}

struct RunnerInfo: Identifiable {
    let id: Int32          // pid của listener / agent
    let kind: String       // GitHub / GitLab / Buildkite / Jenkins
    let label: String      // tên thư mục runner
    let root: String       // thư mục gốc của runner (chứa _diag)
    let busy: Bool         // đang chạy job
    let resultKnown: Bool  // đọc được log -> biết tên job + thành công/lỗi
    let cpu: Double        // tổng %CPU của cây tiến trình
    let rssKB: Int         // tổng RAM của cây tiến trình
    let procCount: Int
}

struct Snapshot {
    var cpu: Double = 0
    var load: (Double, Double, Double) = (0, 0, 0)
    var cores = ProcessInfo.processInfo.activeProcessorCount
    var memUsed: UInt64 = 0
    var memTotal: UInt64 = ProcessInfo.processInfo.physicalMemory
    var memPressure: Int32 = 1       // 1 normal, 2 warn, 4 critical
    var swapUsed: UInt64 = 0
    var diskFree: Int64 = 0
    var diskTotal: Int64 = 0
    var netIn: Double = 0            // bytes/s
    var netOut: Double = 0
    var thermal: ProcessInfo.ThermalState = .nominal
    var topCPU: [ProcInfo] = []
    var topMem: [ProcInfo] = []
    var runners: [RunnerInfo] = []
    var stoppedRunners: [StoppedRunner] = []
    var offlineRunners: [String: String] = [:]   // root -> lý do mất kết nối GitHub

    var memPct: Double { memTotal == 0 ? 0 : Double(memUsed) / Double(memTotal) * 100 }
    var diskFreePct: Double { diskTotal == 0 ? 0 : Double(diskFree) / Double(diskTotal) * 100 }
    var ciBusy: Int { runners.filter(\.busy).count }
}

// MARK: - Samplers

final class CPUSampler {
    private var prev: [UInt32] = []

    func sample() -> Double {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO,
                                  &cpuCount, &info, &infoCount) == KERN_SUCCESS,
              let info else { return 0 }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }
        let cur = (0..<Int(infoCount)).map { UInt32(bitPattern: info[$0]) }
        defer { prev = cur }
        guard prev.count == cur.count else { return 0 }

        var busy: UInt64 = 0, total: UInt64 = 0
        let stride = Int(CPU_STATE_MAX)
        for c in 0..<Int(cpuCount) {
            let b = c * stride
            let user = UInt64(cur[b + Int(CPU_STATE_USER)] &- prev[b + Int(CPU_STATE_USER)])
            let sys  = UInt64(cur[b + Int(CPU_STATE_SYSTEM)] &- prev[b + Int(CPU_STATE_SYSTEM)])
            let nice = UInt64(cur[b + Int(CPU_STATE_NICE)] &- prev[b + Int(CPU_STATE_NICE)])
            let idle = UInt64(cur[b + Int(CPU_STATE_IDLE)] &- prev[b + Int(CPU_STATE_IDLE)])
            busy += user + sys + nice
            total += user + sys + nice + idle
        }
        return total == 0 ? 0 : Double(busy) / Double(total) * 100
    }
}

final class NetSampler {
    private var prev: [String: (UInt32, UInt32)] = [:]
    private var prevTime: Date?

    /// Trả về (in, out) bytes/s, chỉ tính các interface vật lý en* để tránh đếm trùng VPN/bridge.
    func sample() -> (Double, Double) {
        var ifap: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifap) == 0 else { return (0, 0) }
        defer { freeifaddrs(ifap) }

        var cur: [String: (UInt32, UInt32)] = [:]
        var p = ifap
        while let ifa = p?.pointee {
            defer { p = ifa.ifa_next }
            guard let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK),
                  let data = ifa.ifa_data else { continue }
            let name = String(cString: ifa.ifa_name)
            guard name.hasPrefix("en") else { continue }
            let d = data.assumingMemoryBound(to: if_data.self).pointee
            cur[name] = (d.ifi_ibytes, d.ifi_obytes)
        }

        let now = Date()
        defer { prev = cur; prevTime = now }
        guard let prevTime, now.timeIntervalSince(prevTime) > 0 else { return (0, 0) }
        var dIn: UInt64 = 0, dOut: UInt64 = 0
        for (name, v) in cur {
            guard let o = prev[name] else { continue }
            dIn += UInt64(v.0 &- o.0)      // &- xử lý tràn bộ đếm 32-bit
            dOut += UInt64(v.1 &- o.1)
        }
        let dt = now.timeIntervalSince(prevTime)
        return (Double(dIn) / dt, Double(dOut) / dt)
    }
}

enum Sys {
    static func memory() -> (used: UInt64, swap: UInt64, pressure: Int32) {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        var used: UInt64 = 0
        if r == KERN_SUCCESS {
            let page = UInt64(vm_kernel_page_size)
            // Giống "Memory Used" của Activity Monitor: App + Wired + Compressed
            let app = UInt64(stats.internal_page_count) - UInt64(stats.purgeable_count)
            used = (app + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * page
        }
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        sysctlbyname("vm.swapusage", &swap, &size, nil, 0)
        var level: Int32 = 1
        var lsize = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &lsize, nil, 0)
        return (used, swap.xsu_used, level)
    }

    static func disk() -> (free: Int64, total: Int64) {
        let url = URL(fileURLWithPath: "/")
        let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey,
                                                  .volumeTotalCapacityKey])
        return (v?.volumeAvailableCapacityForImportantUsage ?? 0, Int64(v?.volumeTotalCapacity ?? 0))
    }

    static func load() -> (Double, Double, Double) {
        var l = [Double](repeating: 0, count: 3)
        getloadavg(&l, 3)
        return (l[0], l[1], l[2])
    }

    /// Đọc danh sách tiến trình qua /bin/ps (tham số cố định, không có input người dùng).
    static func processes() -> [ProcInfo] {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/ps")
        task.arguments = ["-axo", "pid=,ppid=,pcpu=,rss=,comm="]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard let out = String(data: data, encoding: .utf8) else { return [] }

        var result: [ProcInfo] = []
        for line in out.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
            guard parts.count == 5, let pid = Int32(parts[0]), let ppid = Int32(parts[1]),
                  let cpu = Double(parts[2]), let rss = Int(parts[3]) else { continue }
            result.append(ProcInfo(pid: pid, ppid: ppid, cpu: cpu, rssKB: rss,
                                   path: String(parts[4]).trimmingCharacters(in: .whitespaces)))
        }
        return result
    }

    static func runners(from procs: [ProcInfo]) -> [RunnerInfo] {
        var children: [Int32: [ProcInfo]] = [:]
        for p in procs { children[p.ppid, default: []].append(p) }

        func descendants(_ pid: Int32) -> [ProcInfo] {
            var out: [ProcInfo] = [], stack = children[pid] ?? []
            while let p = stack.popLast() {
                out.append(p)
                stack.append(contentsOf: children[p.pid] ?? [])
            }
            return out
        }

        var runners: [RunnerInfo] = []
        for p in procs {
            let kind: String
            switch p.name {
            case "Runner.Listener": kind = "GitHub Actions"
            case "gitlab-runner":   kind = "GitLab Runner"
            case "buildkite-agent": kind = "Buildkite"
            case "agent.jar", "jenkins-agent": kind = "Jenkins"
            default: continue
            }
            let desc = descendants(p.pid)
            let tree = [p] + desc
            let busy: Bool
            if kind == "GitHub Actions" {
                busy = desc.contains { $0.name == "Runner.Worker" }
            } else {
                busy = !desc.isEmpty
            }
            // Nhãn: thư mục chứa runner, ví dụ /Users/ci/actions-runner/bin/Runner.Listener -> actions-runner
            var comps = (p.path as NSString).pathComponents
            if comps.last == p.name { comps.removeLast() }
            if comps.last == "bin" { comps.removeLast() }
            let label = comps.last ?? p.name
            let root = NSString.path(withComponents: comps)
            runners.append(RunnerInfo(id: p.pid, kind: kind, label: label, root: root, busy: busy,
                                      resultKnown: kind == "GitHub Actions" && CIJobWatcher.readableLog(root: root) != nil,
                                      cpu: tree.reduce(0) { $0 + $1.cpu },
                                      rssKB: tree.reduce(0) { $0 + $1.rssKB },
                                      procCount: tree.count))
        }
        return runners.sorted { $0.label < $1.label }
    }
}

// MARK: - Notifications

enum Prefs {
    private static func bool(_ k: String) -> Bool { UserDefaults.standard.object(forKey: k) as? Bool ?? true }
    static var notifyResource: Bool { bool("notifyResource") }
    static var notifyCI: Bool { bool("notifyCI") }
}

final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()

    static let ciCategory = "ci-job"

    func setup() {
        let c = UNUserNotificationCenter.current()
        c.delegate = self
        c.setNotificationCategories([
            UNNotificationCategory(identifier: Self.ciCategory, actions: [
                UNNotificationAction(identifier: "open-github", title: "Mở trên GitHub", options: [.foreground]),
                UNNotificationAction(identifier: "open-log", title: "Mở log trên máy", options: [.foreground]),
            ], intentIdentifiers: [])
        ])
        c.requestAuthorization(options: [.alert, .sound]) { ok, err in
            NSLog("SysMon notifications authorized: \(ok) \(err?.localizedDescription ?? "")")
        }
    }

    func send(_ title: String, _ body: String, sound: Bool = true,
              category: String? = nil, userInfo: [String: Any] = [:]) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        if sound { c.sound = .default }
        if let category { c.categoryIdentifier = category }
        c.userInfo = userInfo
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
        let info = response.notification.request.content.userInfo
        guard response.notification.request.content.categoryIdentifier == Self.ciCategory,
              let root = info["root"] as? String, let start = info["start"] as? Double else { return }
        let links = CIJobLinks.resolve(root: root, jobStart: Date(timeIntervalSince1970: start))
        let target: URL?
        switch response.actionIdentifier {
        case "open-log": target = links.log ?? links.web
        default:         target = links.web ?? links.log   // open-github hoặc bấm vào thân thông báo
        }
        if let target { DispatchQueue.main.async { NSWorkspace.shared.open(target) } }
    }
}

/// Tìm log Worker của một job GitHub Actions và dựng link tới trang job.
enum CIJobLinks {
    static func resolve(root: String, jobStart: Date) -> (web: URL?, log: URL?) {
        guard let log = workerLog(diag: root + "/_diag", near: jobStart) else { return (nil, nil) }
        return (webURL(fromWorkerLog: log), log)
    }

    /// Worker_YYYYMMDD-HHMMSS-utc.log được tạo khi job bắt đầu -> chọn file gần thời điểm bắt đầu nhất.
    private static func workerLog(diag: String, near start: Date) -> URL? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd-HHmmss"
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: diag) else { return nil }
        let best = names.compactMap { name -> (String, TimeInterval)? in
            guard name.hasPrefix("Worker_"), name.hasSuffix("-utc.log") else { return nil }
            let stamp = String(name.dropFirst("Worker_".count).dropLast("-utc.log".count))
            guard let d = f.date(from: stamp) else { return nil }
            return (name, abs(d.timeIntervalSince(start)))
        }.min { $0.1 < $1.1 }
        guard let best, best.1 < 300 else { return nil }
        return URL(fileURLWithPath: diag).appendingPathComponent(best.0)
    }

    private static func field(_ key: String, in text: String) -> String? {
        // "k": "run_id",\n "v": "50202556418"   hoặc   "v": 154827183514.0
        let pattern = "\"k\":\\s*\"" + key + "\",\\s*\"v\":\\s*\"?([^\",\\s}]+)"
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }

    private static func webURL(fromWorkerLog url: URL) -> URL? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        let text = String(decoding: h.readData(ofLength: 3_000_000), as: UTF8.self)

        // Kiểm tra chặt từng phần trước khi ghép link (dữ liệu lấy từ file log)
        guard let server = field("server_url", in: text),
              let base = URL(string: server), base.scheme == "https", base.host != nil,
              let repo = field("repository", in: text),
              repo.range(of: "^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", options: .regularExpression) != nil,
              let runID = field("run_id", in: text), runID.allSatisfy(\.isNumber)
        else { return nil }

        var path = "\(server)/\(repo)/actions/runs/\(runID)"
        if let check = field("check_run_id", in: text), let n = Double(check), n > 0 {
            path += "/job/\(Int64(n))"
        }
        return URL(string: path)
    }
}

/// Cảnh báo disk sắp đầy / CPU quá tải, có chống spam (hysteresis + cooldown).
final class ResourceAlerts {
    static let diskWarnPct = 10.0
    static let diskWarnBytes: Int64 = 15_000_000_000
    static let cpuWarnPct = 90.0
    static let cpuWindow = 30                       // 30 mẫu x 2s = 60s liên tục
    private var cpuSamples: [Double] = []
    private var diskAlerted = false, cpuAlerted = false
    private var lastDisk = Date.distantPast, lastCPU = Date.distantPast
    private var memAlerted = false, lastMem = Date.distantPast
    private var memWarnSince: Date?
    private var heatAlerted = false, lastHeat = Date.distantPast

    func evaluate(_ s: Snapshot) {
        cpuSamples.append(s.cpu)
        if cpuSamples.count > Self.cpuWindow { cpuSamples.removeFirst(cpuSamples.count - Self.cpuWindow) }
        guard Prefs.notifyResource else { return }
        let now = Date()

        // Disk
        if s.diskTotal > 0 {
            let low = s.diskFreePct < Self.diskWarnPct || s.diskFree < Self.diskWarnBytes
            if low && (!diskAlerted || now.timeIntervalSince(lastDisk) > 3600) {
                Notifier.shared.send("💾 Ổ đĩa sắp đầy",
                    "Chỉ còn \(Fmt.bytes(s.diskFree)) (\(Fmt.pct(s.diskFreePct))) trống trên /. Build CI có thể lỗi — dọn DerivedData, simulator, cache.")
                diskAlerted = true; lastDisk = now
            } else if !low && s.diskFreePct > Self.diskWarnPct + 2 && s.diskFree > Self.diskWarnBytes + 5_000_000_000 {
                diskAlerted = false
            }
        }

        // RAM: memory pressure (giống màu vàng/đỏ của Activity Monitor)
        // critical -> báo ngay; warning kéo dài >= 60s -> báo
        if s.memPressure >= 2 {
            if memWarnSince == nil { memWarnSince = now }
        } else {
            memWarnSince = nil
        }
        let memCritical = s.memPressure >= 4
        let memWarnLong = memWarnSince.map { now.timeIntervalSince($0) >= 60 } ?? false
        if (memCritical || memWarnLong) && (!memAlerted || now.timeIntervalSince(lastMem) > 1800) {
            let top = s.topMem.prefix(3).map { "\($0.name) \(Fmt.bytes(Int64($0.rssKB) * 1024))" }.joined(separator: ", ")
            let swap = s.swapUsed > 0 ? " • swap \(Fmt.bytes(Int64(s.swapUsed)))" : ""
            let ci = s.ciBusy > 0 ? " • CI đang chạy \(s.ciBusy) job" : ""
            Notifier.shared.send(memCritical ? "🧠 RAM quá tải (critical)" : "🧠 RAM đang căng (warning)",
                "Đã dùng \(Fmt.bytes(Int64(s.memUsed))) / \(Fmt.bytes(Int64(s.memTotal)))\(swap)\(ci). Top: \(top)")
            memAlerted = true; lastMem = now
        } else if s.memPressure < 2 {
            memAlerted = false
        }

        // Nhiệt độ: macOS chỉ công khai trạng thái nhiệt (không có °C qua API public).
        // serious = máy đã bắt đầu giảm hiệu năng (throttle), critical = rất nóng.
        let hot = s.thermal == .serious || s.thermal == .critical
        if hot && (!heatAlerted || now.timeIntervalSince(lastHeat) > 1800) {
            let critical = s.thermal == .critical
            let top = s.topCPU.prefix(3).map { "\($0.name) \(Int($0.cpu))%" }.joined(separator: ", ")
            let ci = s.ciBusy > 0 ? " • CI đang chạy \(s.ciBusy) job" : ""
            Notifier.shared.send(critical ? "🌡️ Máy rất nóng (critical)" : "🌡️ Máy đang nóng — giảm hiệu năng",
                "CPU \(Fmt.pct(s.cpu))\(ci). Build sẽ chậm hơn. Top: \(top)")
            heatAlerted = true; lastHeat = now
        } else if s.thermal == .nominal {
            heatAlerted = false
        }

        // CPU: trung bình 60s
        if cpuSamples.count == Self.cpuWindow {
            let avg = cpuSamples.reduce(0, +) / Double(cpuSamples.count)
            if avg >= Self.cpuWarnPct && (!cpuAlerted || now.timeIntervalSince(lastCPU) > 1800) {
                let top = s.topCPU.prefix(3).map { "\($0.name) \(Int($0.cpu))%" }.joined(separator: ", ")
                let ci = s.ciBusy > 0 ? " • CI đang chạy \(s.ciBusy) job" : ""
                Notifier.shared.send("🔥 CPU quá tải",
                    "CPU trung bình \(Fmt.pct(avg)) trong 1 phút\(ci). Top: \(top)")
                cpuAlerted = true; lastCPU = now
            } else if avg < 70 {
                cpuAlerted = false
            }
        }
    }
}

struct StoppedRunner: Identifiable {
    let id: String         // kind|root
    let kind: String
    let label: String
    let since: Date        // lần cuối còn thấy (hoặc lúc SysMon mở nếu chưa thấy lần nào)
    let neverSeen: Bool    // không chạy từ lúc SysMon khởi động
}

/// Nhớ các runner đã từng thấy (lưu qua các lần mở app) và báo khi runner dừng / chạy lại.
final class RunnerPresence {
    static let grace: TimeInterval = 30       // runner tự cập nhật / restart thường xong trong < 30s
    static let bootGrace: TimeInterval = 90   // sau khi SysMon mở (VD sau khởi động máy), chờ runner lên
    private let defaults: UserDefaults
    private let storeKey = "knownRunners"
    private let started: Date
    private var known: [String: [String: String]]   // id -> {kind, label}
    private var lastSeen: [String: Date] = [:]
    private var wasBusy: [String: Bool] = [:]
    private var alerted: Set<String> = []

    init(defaults: UserDefaults = .standard, now: Date = Date()) {
        self.defaults = defaults
        started = now
        known = defaults.dictionary(forKey: storeKey) as? [String: [String: String]] ?? [:]
    }

    static func id(_ r: RunnerInfo) -> String { r.kind + "|" + r.root }

    /// Bỏ theo dõi runner đã gỡ có chủ đích.
    func forget(_ id: String) {
        known[id] = nil; lastSeen[id] = nil; wasBusy[id] = nil; alerted.remove(id)
        defaults.set(known, forKey: storeKey)
    }

    private func notify(_ title: String, _ body: String) {
        if Prefs.notifyCI { Notifier.shared.send(title, body) }
    }

    func evaluate(_ runners: [RunnerInfo], now: Date = Date()) -> [StoppedRunner] {
        var present = Set<String>()
        var changed = false
        for r in runners {
            let id = Self.id(r)
            present.insert(id)
            if known[id]?["label"] != r.label {
                known[id] = ["kind": r.kind, "label": r.label]; changed = true
            }
            if alerted.remove(id) != nil {
                let down = lastSeen[id].map { " sau " + CIJobWatcher.duration(now.timeIntervalSince($0)) } ?? ""
                notify("✅ Runner CI chạy lại: \(r.label)", "\(r.kind) • hoạt động trở lại\(down)")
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

/// Theo dõi job CI: GitHub Actions đọc _diag/Runner_*.log để biết tên job + kết quả;
/// runner khác thì dựa vào việc có / không có tiến trình con (không biết kết quả).
final class CIJobWatcher {
    private struct LogState {
        var file: String
        var offset: UInt64
        var partial = Data()
        var jobStart: [String: Date] = [:]
    }
    private var logs: [String: LogState] = [:]          // key: runner root

    /// Trạng thái kết nối tới GitHub, suy ra từ log của runner.
    private struct ConnState {
        var offlineSince: Date?
        var reason = ""
        var alerted = false
    }
    private var conn: [String: ConnState] = [:]          // key: runner root
    static let offlineGrace: TimeInterval = 60           // mất kết nối ngắn hơn 60s thì bỏ qua

    /// Runner đang mất kết nối GitHub quá thời gian chờ: root -> lý do.
    func offlineRunners() -> [String: String] {
        conn.compactMapValues { $0.alerted ? $0.reason : nil }
    }
    private var busyPrev: [Int32: Bool] = [:]
    private var genericStart: [Int32: Date] = [:]
    private let ts: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss'Z'"
        return f
    }()

    func poll(_ runners: [RunnerInfo], now: Date = Date()) {
        for r in runners {
            if r.kind == "GitHub Actions" { pollGitHub(r) } else { pollGeneric(r) }
        }
        let present = Set(runners.map(\.root))
        conn = conn.filter { present.contains($0.key) }  // runner đã dừng: để cảnh báo "đã dừng" lo
        for r in runners where r.kind == "GitHub Actions" { checkOffline(r, now: now) }
    }

    private func checkOffline(_ r: RunnerInfo, now: Date) {
        guard var c = conn[r.root], let since = c.offlineSince, !c.alerted,
              now.timeIntervalSince(since) >= Self.offlineGrace else { return }
        c.alerted = true
        conn[r.root] = c
        let reason = c.reason.count > 140 ? String(c.reason.prefix(140)) + "…" : c.reason
        notify("📡 Runner mất kết nối GitHub: \(r.label)",
               "Offline từ \(since.formatted(date: .omitted, time: .shortened)) — sẽ không nhận job. \(reason)")
    }

    private func setOnline(_ r: RunnerInfo, at time: Date, silent: Bool) {
        guard let c = conn[r.root] else { return }
        if c.alerted && !silent {
            let d = c.offlineSince.map { " sau " + Self.duration(time.timeIntervalSince($0)) } ?? ""
            notify("✅ Runner kết nối lại GitHub: \(r.label)", "Đã nhận job trở lại\(d)")
        }
        conn[r.root] = nil
    }

    private func setOffline(_ r: RunnerInfo, at time: Date, reason: String) {
        var c = conn[r.root] ?? ConnState()
        if c.offlineSince == nil { c.offlineSince = time }
        c.reason = reason
        conn[r.root] = c
    }

    private func notify(_ title: String, _ body: String, root: String? = nil, start: Date? = nil) {
        guard Prefs.notifyCI else { return }
        if let root, let start {
            Notifier.shared.send(title, body, category: Notifier.ciCategory,
                                 userInfo: ["root": root, "start": start.timeIntervalSince1970])
        } else {
            Notifier.shared.send(title, body)
        }
    }

    static func duration(_ sec: TimeInterval) -> String {
        let s = Int(sec.rounded())
        return s >= 3600 ? String(format: "%dh %02dm", s / 3600, (s % 3600) / 60)
                         : String(format: "%dm %02ds", s / 60, s % 60)
    }

    private func pollGeneric(_ r: RunnerInfo) {
        defer { busyPrev[r.id] = r.busy }
        guard let prev = busyPrev[r.id], prev != r.busy else { return }
        if r.busy {
            genericStart[r.id] = Date()
            notify("▶️ CI bắt đầu", "\(r.kind) • \(r.label)")
        } else {
            let d = genericStart.removeValue(forKey: r.id).map { " • " + Self.duration(Date().timeIntervalSince($0)) } ?? ""
            let why = r.kind == "GitHub Actions" ? "không đọc được log runner nên không biết kết quả"
                                                 : "runner này không cho biết kết quả"
            notify("⏹ CI kết thúc", "\(r.kind) • \(r.label)\(d) (\(why))")
        }
    }

    /// Log Runner_*.log mới nhất nếu đọc được; nil nếu thư mục/file bị khoá quyền hoặc không có.
    static func readableLog(root: String) -> String? {
        guard let f = newestLog(in: root + "/_diag"), FileManager.default.isReadableFile(atPath: f) else { return nil }
        return f
    }

    private static func newestLog(in dir: String) -> String? {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir) else { return nil }
        func mtime(_ p: String) -> Date {
            (try? fm.attributesOfItem(atPath: p)[.modificationDate] as? Date) ?? .distantPast
        }
        return names.filter { $0.hasPrefix("Runner_") && $0.hasSuffix(".log") }
            .map { dir + "/" + $0 }
            .max { mtime($0) < mtime($1) }
    }

    private func pollGitHub(_ r: RunnerInfo) {
        guard let file = Self.readableLog(root: r.root) else {
            // Không đọc được log (runner chạy dưới user khác, log bị khoá quyền...):
            // chuyển sang dò theo tiến trình Runner.Worker để vẫn báo bắt đầu / kết thúc.
            logs[r.root] = nil
            pollGeneric(r)
            return
        }
        busyPrev[r.id] = r.busy   // giữ đồng bộ để lỡ chuyển sang dự phòng không báo nhầm
        genericStart[r.id] = nil
        let size = ((try? FileManager.default.attributesOfItem(atPath: file)[.size]) as? NSNumber)?.uint64Value ?? 0

        guard var st = logs[r.root] else {
            // Lần đầu thấy runner: không báo lại job cũ, nhưng đọc đoạn cuối log
            // (im lặng) để biết hiện runner có đang mất kết nối GitHub không.
            var st = LogState(file: file, offset: size)
            if let h = FileHandle(forReadingAtPath: file) {
                let from = size > 512_000 ? size - 512_000 : 0
                try? h.seek(toOffset: from)
                let tail = h.readData(ofLength: Int(size - from))
                try? h.close()
                for line in String(decoding: tail, as: UTF8.self).split(separator: "\n") {
                    handle(String(line), runner: r, state: &st, silent: true)
                }
            }
            st.jobStart = [:]
            logs[r.root] = st
            return
        }
        if st.file != file {                         // runner restart -> file log mới
            st = LogState(file: file, offset: 0, jobStart: st.jobStart)
            if var c = conn[r.root] { c.offlineSince = nil; conn[r.root] = c.alerted ? c : nil }
        } else if size < st.offset {                 // file bị cắt
            st.offset = 0; st.partial = Data()
        }
        guard size > st.offset, let h = FileHandle(forReadingAtPath: file) else { logs[r.root] = st; return }
        defer { try? h.close() }
        try? h.seek(toOffset: st.offset)
        let chunk = h.readData(ofLength: Int(min(size - st.offset, 4_000_000)))
        st.offset += UInt64(chunk.count)

        var data = st.partial + chunk
        if let lastNL = data.lastIndex(of: 0x0A) {
            st.partial = Data(data[data.index(after: lastNL)...])
            data = Data(data[...lastNL])
        } else {
            st.partial = data
            logs[r.root] = st
            return
        }
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            handle(String(line), runner: r, state: &st)
        }
        logs[r.root] = st
    }

    /// Dòng mẫu:
    /// [.. INFO Terminal] WRITE LINE: 2026-12-17 10:49:20Z: Running job: guard
    /// [.. INFO Terminal] WRITE LINE: 2026-12-17 10:49:35Z: Job guard completed with result: Failed
    private func handle(_ line: String, runner r: RunnerInfo, state st: inout LogState, silent: Bool = false) {
        let isError: Bool
        let w: Range<String.Index>
        if let x = line.range(of: "WRITE LINE: ") { w = x; isError = false }
        else if let x = line.range(of: "WRITE ERROR: ") { w = x; isError = true }
        else { return }
        let msg = line[w.upperBound...]

        // Thời gian: ưu tiên "2026-12-17 10:49:20Z: ..." trong nội dung, không có thì lấy đầu dòng "[2026-12-17 10:49:20Z ..."
        var time = line.count > 21 ? (ts.date(from: String(line.dropFirst().prefix(20))) ?? Date()) : Date()
        var body = String(msg).trimmingCharacters(in: .whitespacesAndNewlines)
        if let sep = msg.range(of: "Z: "), msg.distance(from: msg.startIndex, to: sep.lowerBound) == 19,
           let t = ts.date(from: String(msg[..<sep.lowerBound]) + "Z") {
            time = t
            body = String(msg[sep.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Kết nối GitHub
        if isError {
            // VD: "Runner connect error: ... Retrying until reconnected." / registration bị xoá / hết quyền
            setOffline(r, at: time, reason: body)
            return
        }
        if body.contains("Listening for Jobs") || body.contains("Runner reconnected") || body.hasPrefix("Running job: ") {
            setOnline(r, at: time, silent: silent)
        }
        if silent { return }

        if body.hasPrefix("Running job: ") {
            let job = String(body.dropFirst("Running job: ".count))
            st.jobStart[job] = time
            notify("▶️ CI bắt đầu: \(job)", "\(r.label)", root: r.root, start: time)
        } else if body.hasPrefix("Job "), let res = body.range(of: " completed with result: ") {
            let job = String(body[body.index(body.startIndex, offsetBy: 4)..<res.lowerBound])
            let result = String(body[res.upperBound...])
            let started = st.jobStart.removeValue(forKey: job)
            let d = started.map { " • " + Self.duration(time.timeIntervalSince($0)) } ?? ""
            let start = started ?? time
            switch result {
            case "Succeeded":
                notify("✅ CI thành công: \(job)", "\(r.label)\(d)", root: r.root, start: start)
            case "Canceled", "Cancelled":
                notify("⏹ CI bị huỷ: \(job)", "\(r.label)\(d)", root: r.root, start: start)
            default:
                notify("❌ CI lỗi: \(job)", "\(r.label)\(d) • result: \(result)", root: r.root, start: start)
            }
        }
    }
}

// MARK: - Monitor

struct HistoryPoint: Identifiable {
    let id: Int
    let cpu: Double
    let mem: Double
}

final class Monitor: ObservableObject {
    @Published var snap = Snapshot()
    @Published var history: [HistoryPoint] = []

    private let cpu = CPUSampler()
    private let net = NetSampler()
    private let alerts = ResourceAlerts()
    private let jobs = CIJobWatcher()
    private let presence = RunnerPresence()

    func forgetRunner(_ id: String) {
        snap.stoppedRunners.removeAll { $0.id == id }
        queue.async { self.presence.forget(id) }
    }
    private let queue = DispatchQueue(label: "sysmon.sampler", qos: .utility)
    private var timer: Timer?
    private var tick = 0
    let interval: TimeInterval = 2

    init() {
        _ = cpu.sample(); _ = net.sample()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        timer?.tolerance = 0.3
        refresh()
    }

    private func refresh() {
        queue.async { [weak self] in
            guard let self else { return }
            var s = Snapshot()
            s.cpu = self.cpu.sample()
            s.load = Sys.load()
            let m = Sys.memory()
            s.memUsed = m.used; s.swapUsed = m.swap; s.memPressure = m.pressure
            let d = Sys.disk()
            s.diskFree = d.free; s.diskTotal = d.total
            (s.netIn, s.netOut) = self.net.sample()
            s.thermal = ProcessInfo.processInfo.thermalState
            let procs = Sys.processes()
            s.topCPU = Array(procs.sorted { $0.cpu > $1.cpu }.prefix(5))
            s.topMem = Array(procs.sorted { $0.rssKB > $1.rssKB }.prefix(5))
            s.runners = Sys.runners(from: procs)
            self.alerts.evaluate(s)
            self.jobs.poll(s.runners)
            s.stoppedRunners = self.presence.evaluate(s.runners)
            s.offlineRunners = self.jobs.offlineRunners()
            DispatchQueue.main.async {
                self.snap = s
                self.tick += 1
                self.history.append(HistoryPoint(id: self.tick, cpu: s.cpu, mem: s.memPct))
                if self.history.count > 90 { self.history.removeFirst(self.history.count - 90) }
            }
        }
    }
}

// MARK: - Formatting

enum Fmt {
    static func bytes(_ b: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: b, countStyle: .memory)
    }
    static func gb(_ b: Int64) -> String { String(format: "%.0fG", Double(b) / 1_000_000_000) }
    static func rate(_ bps: Double) -> String {
        switch bps {
        case ..<1_000: return String(format: "%.0fB", bps)
        case ..<1_000_000: return String(format: "%.0fK", bps / 1_000)
        case ..<1_000_000_000: return String(format: "%.1fM", bps / 1_000_000)
        default: return String(format: "%.2fG", bps / 1_000_000_000)
        }
    }
    static func pct(_ v: Double) -> String { String(format: "%.0f%%", v) }
}

func levelColor(_ pct: Double, warn: Double = 70, crit: Double = 90) -> Color {
    pct >= crit ? .red : pct >= warn ? .orange : .green
}

// MARK: - Views

struct MenuLabel: View {
    @ObservedObject var mon: Monitor
    @AppStorage("showCPU") var showCPU = true
    @AppStorage("showMem") var showMem = true
    @AppStorage("showDisk") var showDisk = true
    @AppStorage("showNet") var showNet = true
    @AppStorage("showCI") var showCI = true

    var text: String {
        let s = mon.snap
        var parts: [String] = []
        if showCI, !s.stoppedRunners.isEmpty { parts.append("⛔CI") }
        else if showCI, !s.offlineRunners.isEmpty { parts.append("📡CI") }
        else if showCI, !s.runners.isEmpty { parts.append(s.ciBusy > 0 ? "▶CI\(s.ciBusy)" : "CI") }
        if showCPU { parts.append("C" + Fmt.pct(s.cpu)) }
        if showMem { parts.append("M" + Fmt.pct(s.memPct)) }
        if showDisk { parts.append("D" + Fmt.gb(s.diskFree)) }
        if showNet { parts.append("↓" + Fmt.rate(s.netIn) + " ↑" + Fmt.rate(s.netOut)) }
        let warn = s.diskFreePct < 10 || s.memPressure >= 4 || s.thermal == .critical || s.thermal == .serious
        if parts.isEmpty { parts.append("SysMon") }
        return (warn ? "⚠︎ " : "") + parts.joined(separator: " ")
    }

    var body: some View {
        Text(text).monospacedDigit()
    }
}

struct Bar: View {
    let title: String
    let value: String
    let pct: Double
    let color: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(value).font(.caption.monospacedDigit())
            }
            ProgressView(value: min(max(pct, 0), 100), total: 100).tint(color)
        }
    }
}

struct ProcRow: View {
    let name: String
    let value: String
    var body: some View {
        HStack {
            Text(name).lineLimit(1).truncationMode(.middle)
            Spacer()
            Text(value).monospacedDigit().foregroundStyle(.secondary)
        }
        .font(.caption)
    }
}

struct Panel: View {
    @ObservedObject var mon: Monitor
    @AppStorage("showCPU") var showCPU = true
    @AppStorage("showMem") var showMem = true
    @AppStorage("showDisk") var showDisk = true
    @AppStorage("showNet") var showNet = true
    @AppStorage("showCI") var showCI = true
    @AppStorage("notifyResource") var notifyResource = true
    @AppStorage("notifyCI") var notifyCI = true
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var pressureText: String {
        switch mon.snap.memPressure {
        case 4: return "critical"
        case 2: return "warning"
        default: return "normal"
        }
    }

    var thermalText: String {
        switch mon.snap.thermal {
        case .nominal: return "bình thường"
        case .fair: return "hơi nóng"
        case .serious: return "nóng — đang throttle"
        case .critical: return "rất nóng"
        @unknown default: return "?"
        }
    }

    var body: some View {
        let s = mon.snap
        VStack(alignment: .leading, spacing: 10) {
            // Biểu đồ 3 phút gần nhất
            Chart(mon.history) { p in
                LineMark(x: .value("t", p.id), y: .value("%", p.cpu), series: .value("k", "CPU"))
                    .foregroundStyle(.blue)
                LineMark(x: .value("t", p.id), y: .value("%", p.mem), series: .value("k", "RAM"))
                    .foregroundStyle(.purple)
            }
            .chartYScale(domain: 0...100)
            .chartXAxis(.hidden)
            .chartYAxis { AxisMarks(values: [0, 50, 100]) }
            .frame(height: 70)
            HStack(spacing: 12) {
                Label("CPU", systemImage: "circle.fill").foregroundStyle(.blue)
                Label("RAM", systemImage: "circle.fill").foregroundStyle(.purple)
                Spacer()
                Text("3 phút gần nhất").foregroundStyle(.secondary)
            }
            .font(.caption2)

            Bar(title: "CPU (\(s.cores) core)", value: Fmt.pct(s.cpu), pct: s.cpu, color: levelColor(s.cpu))
            Text(String(format: "Load avg: %.2f  %.2f  %.2f   •   Nhiệt: %@", s.load.0, s.load.1, s.load.2, thermalText))
                .font(.caption2).foregroundStyle(.secondary)

            Bar(title: "RAM — pressure: \(pressureText)",
                value: "\(Fmt.bytes(Int64(s.memUsed))) / \(Fmt.bytes(Int64(s.memTotal)))",
                pct: s.memPct,
                color: s.memPressure >= 4 ? .red : s.memPressure >= 2 ? .orange : .green)
            if s.swapUsed > 0 {
                Text("Swap đang dùng: \(Fmt.bytes(Int64(s.swapUsed)))").font(.caption2).foregroundStyle(.secondary)
            }

            Bar(title: "Disk / — còn trống \(Fmt.pct(s.diskFreePct))",
                value: "\(Fmt.bytes(s.diskFree)) trống / \(Fmt.bytes(s.diskTotal))",
                pct: 100 - s.diskFreePct,
                color: levelColor(100 - s.diskFreePct, warn: 80, crit: 90))

            HStack {
                Text("Network").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("↓ \(Fmt.rate(s.netIn))/s   ↑ \(Fmt.rate(s.netOut))/s").font(.caption.monospacedDigit())
            }

            Divider()
            Text("CI runners").font(.headline)
            if s.runners.isEmpty && s.stoppedRunners.isEmpty {
                Text("Không thấy runner nào đang chạy").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(s.stoppedRunners) { r in
                HStack(alignment: .top) {
                    Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(r.label).font(.caption.bold())
                        Text(r.neverSeen
                             ? "\(r.kind) • không chạy từ lúc SysMon mở"
                             : "\(r.kind) • đã dừng lúc \(r.since.formatted(date: .omitted, time: .shortened))")
                            .font(.caption2).foregroundStyle(.red)
                    }
                    Spacer()
                    Button("Bỏ theo dõi") { mon.forgetRunner(r.id) }
                        .font(.caption2)
                        .help("Dùng khi runner này đã được gỡ có chủ đích")
                }
            }
            ForEach(s.runners) { r in
                HStack(alignment: .top) {
                    Image(systemName: r.busy ? "play.circle.fill" : "pause.circle")
                        .foregroundStyle(r.busy ? .green : .secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(r.label)").font(.caption.bold())
                        Text("\(r.kind) • \(r.busy ? "đang chạy job" : "idle") • \(r.procCount) proc"
                             + (r.resultKnown ? "" : " • không biết kết quả job"))
                            .font(.caption2).foregroundStyle(.secondary)
                        if s.offlineRunners[r.root] != nil {
                            Text("Mất kết nối GitHub — không nhận job")
                                .font(.caption2).foregroundStyle(.orange)
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(Fmt.pct(r.cpu) + " CPU").font(.caption.monospacedDigit())
                        Text(Fmt.bytes(Int64(r.rssKB) * 1024)).font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Divider()
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Top CPU").font(.caption.bold())
                    ForEach(s.topCPU) { p in ProcRow(name: p.name, value: String(format: "%.0f%%", p.cpu)) }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Top RAM").font(.caption.bold())
                    ForEach(s.topMem) { p in ProcRow(name: p.name, value: Fmt.bytes(Int64(p.rssKB) * 1024)) }
                }
            }

            Divider()
            Text("Hiện trên menu bar").font(.caption).foregroundStyle(.secondary)
            HStack {
                Toggle("CI", isOn: $showCI)
                Toggle("CPU", isOn: $showCPU)
                Toggle("RAM", isOn: $showMem)
                Toggle("Disk", isOn: $showDisk)
                Toggle("Net", isOn: $showNet)
            }
            .toggleStyle(.checkbox).font(.caption)

            Text("Thông báo").font(.caption).foregroundStyle(.secondary)
            HStack {
                Toggle("Disk / CPU / RAM / Nhiệt", isOn: $notifyResource)
                Toggle("CI", isOn: $notifyCI)
                Spacer()
                Button("Gửi thử") {
                    Notifier.shared.send("SysMon", "Thông báo đang hoạt động ✅")
                }
            }
            .toggleStyle(.checkbox).font(.caption)

            HStack {
                Toggle("Mở cùng macOS", isOn: $launchAtLogin)
                    .toggleStyle(.checkbox).font(.caption)
                    .onChange(of: launchAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() }
                            else { try SMAppService.mainApp.unregister() }
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                Spacer()
                Button("Activity Monitor") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
                }
                Button("Thoát") { NSApp.terminate(nil) }
            }
            .font(.caption)
            if let loginError {
                Text(loginError).font(.caption2).foregroundStyle(.red)
            }
        }
        .padding(14)
        .frame(width: 380)
    }
}

@main
struct SysMonApp: App {
    @StateObject private var mon = Monitor()

    init() {
        Notifier.shared.setup()
        // Bật/tắt "Mở cùng macOS" từ dòng lệnh:
        //   open -a /Applications/SysMon.app --args --enable-login-item
        let args = CommandLine.arguments
        do {
            if args.contains("--enable-login-item") { try SMAppService.mainApp.register() }
            if args.contains("--disable-login-item") { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("SysMon login item: \(error.localizedDescription)")
        }
        if args.contains("--test-notification") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                Notifier.shared.send("SysMon", "Thông báo đang hoạt động ✅")
            }
        }
        if args.contains("--enable-login-item") || args.contains("--disable-login-item") {
            NSLog("SysMon login item status: \(SMAppService.mainApp.status.rawValue)")
        }
    }

    var body: some Scene {
        MenuBarExtra {
            Panel(mon: mon)
        } label: {
            MenuLabel(mon: mon)
        }
        .menuBarExtraStyle(.window)
    }
}
