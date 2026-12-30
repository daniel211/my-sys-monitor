import Foundation

/// Theo dõi job CI: GitHub Actions đọc _diag/Runner_*.log để biết tên job + kết quả;
/// runner khác thì dựa vào việc có / không có tiến trình con (không biết kết quả).
public final class CIJobWatcher {
    public static let offlineGrace: TimeInterval = 60    // mất kết nối ngắn hơn 60s thì bỏ qua
    /// Runner tự hồi phục có khi không ghi dòng nào: yên lặng (không lỗi mới) chừng này thì coi là đã kết nối lại.
    /// Phải dài hơn một vòng thử lại của runner (log thật: khoảng 1 phút).
    static let quietReconnect: TimeInterval = 5 * 60
    static let initialTailBytes: UInt64 = 512_000        // lần đầu: đọc đoạn cuối log để biết trạng thái kết nối
    static let maxChunkBytes: UInt64 = 4_000_000         // mỗi lần poll đọc tối đa từng này

    private struct LogState {
        var file: String
        var offset: UInt64
        var partial = Data()
        var jobStart: [String: Date] = [:]
    }

    /// Trạng thái kết nối tới GitHub, suy ra từ log của runner.
    private struct ConnState {
        var offlineSince: Date?
        var lastError: Date?
        var reason = ""
        var retryable = true                             // runner còn tự thử lại (false: vd registration bị xoá)
        var alerted = false
    }

    private let notifier: NotificationSending
    private let enabled: () -> Bool
    private var logs: [String: LogState] = [:]          // key: runner root
    private var conn: [String: ConnState] = [:]          // key: runner root
    private var jobs: [String: RunnerJobStatus] = [:]    // key: runner root
    private var busyPrev: [Int32: Bool] = [:]
    private var genericStart: [Int32: Date] = [:]

    public init(notifier: NotificationSending, enabled: @escaping () -> Bool = { Prefs.notifyCI }) {
        self.notifier = notifier
        self.enabled = enabled
    }

    /// Runner đang mất kết nối GitHub quá thời gian chờ: root -> lý do.
    public func offlineRunners() -> [String: String] {
        conn.compactMapValues { $0.alerted ? $0.reason : nil }
    }

    /// Job đang chạy và job gần nhất: root -> trạng thái. Không có mục cho runner không đọc được log.
    public func jobStatus() -> [String: RunnerJobStatus] { jobs }

    public func poll(_ runners: [RunnerInfo], now: Date = Date()) {
        for r in runners {
            if r.kind == .githubActions { pollGitHub(r, now: now) } else { pollGeneric(r, now: now) }
        }
        let present = Set(runners.map(\.root))
        conn = conn.filter { present.contains($0.key) }  // runner đã dừng: để cảnh báo "đã dừng" lo
        for r in runners where r.kind == .githubActions {
            inferReconnect(r, now: now)                  // xét cả khi file log không dài thêm
            checkOffline(r, now: now)
            if r.busy { jobs[r.root]?.loadDetails(root: r.root) }
        }
    }

    // MARK: Kết nối GitHub

    private func checkOffline(_ r: RunnerInfo, now: Date) {
        guard var c = conn[r.root], let since = c.offlineSince, !c.alerted,
              now.timeIntervalSince(since) >= Self.offlineGrace else { return }
        c.alerted = true
        conn[r.root] = c
        let reason = c.reason.count > 140 ? String(c.reason.prefix(140)) + "…" : c.reason
        notify("📡 Runner mất kết nối GitHub: \(r.displayName)",
               "Offline từ \(since.formatted(date: .omitted, time: .shortened)) — sẽ không nhận job. \(reason)")
    }

    private func setOnline(_ r: RunnerInfo, at time: Date, silent: Bool) {
        guard let c = conn[r.root] else { return }
        if c.alerted && !silent {
            // Chỉ có một mốc lỗi thì không biết mất kết nối bao lâu
            let d = c.offlineSince.map { time.timeIntervalSince($0) }.flatMap { $0 > 0 ? " sau " + Fmt.duration($0) : nil } ?? ""
            notify("✅ Runner kết nối lại GitHub: \(r.displayName)", "Đã nhận job trở lại\(d)")
        }
        conn[r.root] = nil
    }

    /// - Parameter reason: lý do runner in ra Terminal; nil nếu chỉ biết là không lấy được job.
    private func setOffline(_ r: RunnerInfo, at time: Date, reason: String?, silent: Bool) {
        inferReconnect(r, now: time, silent: silent)     // đợt lỗi trước đã qua thì tính đợt mới
        var c = conn[r.root] ?? ConnState()
        if c.offlineSince == nil { c.offlineSince = time }
        c.lastError = time
        let retryable = reason?.hasPrefix("Runner connect error") ?? true
        if c.retryable || !retryable {                   // lỗi tạm thời không đè lên lỗi phải tự xử lý
            if let reason { c.reason = reason }
            else if c.reason.isEmpty { c.reason = "Runner thử nhiều lần vẫn không lấy được job từ GitHub." }
            c.retryable = retryable
        }
        conn[r.root] = c
    }

    /// Lỗi lẻ: không tự gây mất kết nối, chỉ cho biết runner đang mất kết nối vẫn còn lỗi.
    private func noteError(_ r: RunnerInfo, at time: Date, silent: Bool) {
        inferReconnect(r, now: time, silent: silent)
        conn[r.root]?.lastError = time
    }

    private func inferReconnect(_ r: RunnerInfo, now: Date, silent: Bool = false) {
        guard let c = conn[r.root], c.retryable, let last = c.lastError,
              now.timeIntervalSince(last) >= Self.quietReconnect else { return }
        setOnline(r, at: last, silent: silent)
    }

    private func notify(_ title: String, _ body: String, ciJob: CIJobContext? = nil) {
        guard enabled() else { return }
        notifier.send(title, body, ciJob: ciJob)
    }

    // MARK: Runner không đọc được log

    private func pollGeneric(_ r: RunnerInfo, now: Date) {
        defer { busyPrev[r.id] = r.busy }
        guard let prev = busyPrev[r.id], prev != r.busy else { return }
        if r.busy {
            genericStart[r.id] = now
            notify("▶️ CI bắt đầu", "\(r.kind) • \(r.displayName)")
        } else {
            let d = genericStart.removeValue(forKey: r.id).map { " • " + Fmt.duration(now.timeIntervalSince($0)) } ?? ""
            let why = r.kind == .githubActions ? "không đọc được log runner nên không biết kết quả"
                                               : "runner này không cho biết kết quả"
            notify("⏹ CI kết thúc", "\(r.kind) • \(r.displayName)\(d) (\(why))")
        }
    }

    // MARK: GitHub Actions (đọc log)

    private func pollGitHub(_ r: RunnerInfo, now: Date) {
        guard let file = RunnerLogFiles.readableLog(root: r.root) else {
            // Không đọc được log (runner chạy dưới user khác, log bị khoá quyền...):
            // chuyển sang dò theo tiến trình Runner.Worker để vẫn báo bắt đầu / kết thúc.
            logs[r.root] = nil
            jobs[r.root] = nil
            pollGeneric(r, now: now)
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
                let from = size > Self.initialTailBytes ? size - Self.initialTailBytes : 0
                try? h.seek(toOffset: from)
                let tail = h.readData(ofLength: Int(size - from))
                try? h.close()
                for line in String(decoding: tail, as: UTF8.self).split(separator: "\n") {
                    handle(String(line), runner: r, state: &st, now: now, silent: true)
                }
            }
            st.jobStart = [:]
            if jobs[r.root] == nil, let last = RunnerLogFiles.lastJobInOldLogs(root: r.root) {
                jobs[r.root] = RunnerJobStatus(last: last)
            }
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
        let chunk = h.readData(ofLength: Int(min(size - st.offset, Self.maxChunkBytes)))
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
            handle(String(line), runner: r, state: &st, now: now)
        }
        logs[r.root] = st
    }

    private func handle(_ line: String, runner r: RunnerInfo, state st: inout LogState,
                        now: Date, silent: Bool = false) {
        guard let entry = RunnerLogParser.parse(line, now: now) else { return }
        let time = entry.time
        for event in entry.events {
            switch event {
            case .offline(let reason):
                setOffline(r, at: time, reason: reason, silent: silent)
            case .pollFailed:
                setOffline(r, at: time, reason: nil, silent: silent)
            case .connectionError:
                noteError(r, at: time, silent: silent)
            case .online:
                setOnline(r, at: time, silent: silent)
            case .jobStarted(let job):
                jobs[r.root, default: RunnerJobStatus()].started(job, at: time)
                guard !silent else { continue }
                st.jobStart[job] = time
                notify("▶️ CI bắt đầu: \(job)", "\(r.displayName)", ciJob: CIJobContext(root: r.root, start: time))
            case .jobCompleted(let job, let result):
                jobs[r.root, default: RunnerJobStatus()].completed(job, result: result, at: time)
                guard !silent else { continue }
                let started = st.jobStart.removeValue(forKey: job)
                let d = started.map { " • " + Fmt.duration(time.timeIntervalSince($0)) } ?? ""
                let ctx = CIJobContext(root: r.root, start: started ?? time)
                switch result {
                case "Succeeded":
                    notify("✅ CI thành công: \(job)", "\(r.displayName)\(d)", ciJob: ctx)
                case "Canceled", "Cancelled":
                    notify("⏹ CI bị huỷ: \(job)", "\(r.displayName)\(d)", ciJob: ctx)
                default:
                    notify("❌ CI lỗi: \(job)", "\(r.displayName)\(d) • result: \(result)", ciJob: ctx)
                }
            }
        }
    }
}
